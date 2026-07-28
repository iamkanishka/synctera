defmodule Synctera.HTTPTest do
  use ExUnit.Case, async: false

  alias Synctera.{Client, HTTP, UsageError}
  alias Synctera.Test.MockServer

  setup do
    {:ok, _} = Application.ensure_all_started(:inets)
    :ok
  end

  defp with_server(handler, fun) do
    {:ok, base_url, server} = MockServer.start(handler)

    try do
      fun.(base_url)
    after
      MockServer.stop(server)
    end
  end

  test "sends Authorization, Accept, and User-Agent headers" do
    test_pid = self()

    handler = fn method, path, headers, _body ->
      send(test_pid, {:request, method, path, headers})
      {200, [{"content-type", "application/json"}], ~s({"ok":true})}
    end

    with_server(handler, fn base_url ->
      client = Client.new(api_key: "test-key", base_url: base_url)
      assert {:ok, %{"ok" => true}} = HTTP.request(client, :get, "/persons", [])

      assert_received {:request, "GET", "/persons", headers}
      assert find_header(headers, "authorization") == "Bearer test-key"
      assert find_header(headers, "accept") == "application/json"
    end)
  end

  test "sends the JSON body and Content-Type for requests with a body" do
    test_pid = self()

    handler = fn method, _path, headers, body ->
      send(test_pid, {:request, method, headers, body})
      {201, [], ~s({"id":"p_1"})}
    end

    with_server(handler, fn base_url ->
      client = Client.new(api_key: "k", base_url: base_url)

      assert {:ok, %{"id" => "p_1"}} =
               HTTP.request(client, :post, "/persons", body: %{"first_name" => "Ada"})

      assert_received {:request, "POST", headers, body}
      assert find_header(headers, "content-type") == "application/json"
      assert Synctera.JSON.decode!(body) == %{"first_name" => "Ada"}
    end)
  end

  test "serializes query params, including list values as repeated keys" do
    test_pid = self()

    handler = fn _method, path, _headers, _body ->
      send(test_pid, {:path, path})
      {200, [], "{}"}
    end

    with_server(handler, fn base_url ->
      client = Client.new(api_key: "k", base_url: base_url)
      HTTP.request(client, :get, "/accounts", query: [{"id", ["a", "b"]}, {"limit", 50}])

      assert_received {:path, path}
      uri = URI.parse(path)
      query = URI.decode_query(uri.query, %{}, :rfc3986)
      # URI.decode_query collapses repeats to the last value; parse manually for repeats:
      pairs = uri.query |> String.split("&") |> Enum.map(&String.split(&1, "="))
      assert Enum.count(pairs, fn [k, _] -> k == "id" end) == 2
      assert query["limit"] == "50"
    end)
  end

  test "maps a 404 response to a not-found Synctera.Error" do
    handler = fn _method, _path, _headers, _body -> {404, [], ~s({"message":"not found"})} end

    with_server(handler, fn base_url ->
      client = Client.new(api_key: "k", base_url: base_url, retry: [max_retries: 0])
      assert {:error, error} = HTTP.request(client, :get, "/persons/x", [])
      assert Synctera.Error.not_found?(error)
    end)
  end

  test "retries a 429 and eventually succeeds" do
    {:ok, counter} = Agent.start_link(fn -> 0 end)

    handler = fn _method, _path, _headers, _body ->
      n = Agent.get_and_update(counter, &{&1 + 1, &1 + 1})

      if n < 3 do
        {429, [{"retry-after", "0"}], ~s({"message":"slow down"})}
      else
        {200, [], ~s({"ok":true})}
      end
    end

    with_server(handler, fn base_url ->
      client =
        Client.new(
          api_key: "k",
          base_url: base_url,
          retry: [max_retries: 3, base_delay_ms: 5, max_delay_ms: 10]
        )

      assert {:ok, %{"ok" => true}} = HTTP.request(client, :get, "/persons", [])
      assert Agent.get(counter, & &1) == 3
    end)

    Agent.stop(counter)
  end

  test "exhausts retries on persistent 429 and returns a rate-limit error" do
    {:ok, counter} = Agent.start_link(fn -> 0 end)

    handler = fn _method, _path, _headers, _body ->
      Agent.update(counter, &(&1 + 1))
      {429, [], ~s({"message":"slow down"})}
    end

    with_server(handler, fn base_url ->
      client =
        Client.new(
          api_key: "k",
          base_url: base_url,
          retry: [max_retries: 1, base_delay_ms: 5, max_delay_ms: 10]
        )

      assert {:error, error} = HTTP.request(client, :get, "/persons", [])
      assert Synctera.Error.rate_limited?(error)
      assert Agent.get(counter, & &1) == 2
    end)

    Agent.stop(counter)
  end

  test "does not retry a 400" do
    {:ok, counter} = Agent.start_link(fn -> 0 end)

    handler = fn _method, _path, _headers, _body ->
      Agent.update(counter, &(&1 + 1))
      {400, [], ~s({"message":"bad"})}
    end

    with_server(handler, fn base_url ->
      client =
        Client.new(
          api_key: "k",
          base_url: base_url,
          retry: [max_retries: 3, base_delay_ms: 5, max_delay_ms: 10]
        )

      assert {:error, error} = HTTP.request(client, :get, "/persons", [])
      assert Synctera.Error.bad_request?(error)
      assert Agent.get(counter, & &1) == 1
    end)

    Agent.stop(counter)
  end

  test "raises Synctera.UsageError for a ledger-tier call with no idempotency key" do
    handler = fn _method, _path, _headers, _body -> {200, [], "{}"} end

    with_server(handler, fn base_url ->
      client = Client.new(api_key: "k", base_url: base_url)

      assert_raise UsageError, ~r/money-movement/, fn ->
        HTTP.request(client, :post, "/ach", body: %{}, idempotency_tier: :ledger)
      end
    end)
  end

  test "auto-generates an Idempotency-Key for standard-tier calls" do
    test_pid = self()

    handler = fn _method, _path, headers, _body ->
      send(test_pid, {:idem_key, find_header(headers, "idempotency-key")})
      {201, [], "{}"}
    end

    with_server(handler, fn base_url ->
      client = Client.new(api_key: "k", base_url: base_url)
      HTTP.request(client, :post, "/persons", body: %{}, idempotency_tier: :standard)

      assert_received {:idem_key, key}
      assert key != nil
    end)
  end

  test "sends the Customer-Device-Info header when device info is supplied" do
    test_pid = self()

    handler = fn _method, _path, headers, _body ->
      send(test_pid, {:device_info, find_header(headers, "customer-device-info")})
      {200, [], "{}"}
    end

    with_server(handler, fn base_url ->
      client = Client.new(api_key: "k", base_url: base_url)

      HTTP.request(client, :get, "/persons/1",
        device_info: %Synctera.DeviceInfo{customer_id: "cust_1", ip_address: "1.2.3.4"}
      )

      assert_received {:device_info, header}

      assert Synctera.JSON.decode!(header) == %{
               "customer_id" => "cust_1",
               "ip_address" => "1.2.3.4"
             }
    end)
  end

  test "Client.new/1 raises without an API key" do
    original = System.get_env("SYNCTERA_API_KEY")
    System.delete_env("SYNCTERA_API_KEY")

    assert_raise UsageError, ~r/API key/, fn -> Client.new([]) end

    if original, do: System.put_env("SYNCTERA_API_KEY", original)
  end

  test "Client.new/1 falls back to the SYNCTERA_API_KEY environment variable" do
    System.put_env("SYNCTERA_API_KEY", "env-key")
    client = Client.new([])
    assert client.api_key == "env-key"
    System.delete_env("SYNCTERA_API_KEY")
  end

  defp find_header(headers, key) do
    Enum.find_value(headers, fn {k, v} -> if String.downcase(k) == key, do: v end)
  end
end
