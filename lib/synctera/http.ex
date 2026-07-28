defmodule Synctera.HTTP do
  @moduledoc """
  Low-level request executor built on Erlang/OTP's built-in `:httpc` (part of
  `:inets`) — no third-party HTTP client dependency required. Handles auth,
  idempotency key resolution, device-info headers, retries with backoff, and
  error mapping.
  """

  alias Synctera.{Client, Error, Idempotency, Retry}

  @type method :: :get | :post | :put | :patch | :delete

  @type request_opts :: [
          query: [{String.t(), term()}],
          body: term(),
          idempotency_tier: Idempotency.tier(),
          idempotency_key: String.t() | nil,
          device_info: Synctera.DeviceInfo.t() | nil
        ]

  @doc """
  Executes a single API call. `path` is the request path (e.g. `"/persons"`).
  Returns `{:ok, decoded_json}` or `{:error, %Synctera.Error{}}` (or
  `{:error, {:connection_error, reason}}` for transport-level failures after
  retries are exhausted).
  """
  @spec request(Client.t(), method(), String.t(), request_opts()) ::
          {:ok, Synctera.JSON.json()} | {:error, Error.t() | {:connection_error, term()}}
  def request(%Client{} = client, method, path, opts \\ []) do
    tier = Keyword.get(opts, :idempotency_tier, :none)
    supplied_key = Keyword.get(opts, :idempotency_key)

    idem_key =
      Idempotency.resolve_key(tier, supplied_key, client.auto_generate_ledger_idempotency_keys)

    device_info = Keyword.get(opts, :device_info) || client.default_device_info
    query = Keyword.get(opts, :query, [])
    body = Keyword.get(opts, :body)

    url = client.base_url <> path <> query_string(query)
    headers = build_headers(client, idem_key, device_info, body != nil)
    encoded_body = body && Synctera.JSON.encode!(body)

    do_request_with_retries(client, method, url, headers, encoded_body, 0, nil)
  end

  defp build_headers(client, idem_key, device_info, has_body?) do
    base = [
      {~c"authorization", String.to_charlist("Bearer " <> client.api_key)},
      {~c"accept", ~c"application/json"},
      {~c"user-agent", ~c"synctera-elixir"}
    ]

    base =
      if idem_key, do: [{~c"idempotency-key", String.to_charlist(idem_key)} | base], else: base

    base =
      if device_info,
        do: [
          {~c"customer-device-info",
           String.to_charlist(Synctera.DeviceInfo.header_value(device_info))}
          | base
        ],
        else: base

    extra =
      Enum.map(client.default_headers, fn {k, v} ->
        {String.to_charlist(k), String.to_charlist(v)}
      end)

    content_type_note = has_body?

    {base ++ extra, content_type_note}
  end

  defp do_request_with_retries(
         client,
         method,
         url,
         {headers, has_body?},
         encoded_body,
         attempt,
         last_error
       ) do
    started_at = System.monotonic_time(:millisecond)

    result =
      if has_body? do
        :httpc.request(
          httpc_method(method),
          {String.to_charlist(url), headers, ~c"application/json", encoded_body || ""},
          http_options(client),
          body_format: :binary
        )
      else
        :httpc.request(
          httpc_method(method),
          {String.to_charlist(url), headers},
          http_options(client),
          body_format: :binary
        )
      end

    case result do
      {:ok, {{_http_version, status, _reason_phrase}, resp_headers, resp_body}} ->
        handle_response(
          client,
          method,
          url,
          {headers, has_body?},
          encoded_body,
          attempt,
          started_at,
          status,
          resp_headers,
          resp_body
        )

      {:error, reason} ->
        if attempt < client.retry.max_retries do
          sleep(Retry.backoff_delay_ms(attempt, client.retry, nil))

          do_request_with_retries(
            client,
            method,
            url,
            {headers, has_body?},
            encoded_body,
            attempt + 1,
            {:connection_error, reason}
          )
        else
          {:error, last_error || {:connection_error, reason}}
        end
    end
  end

  defp handle_response(
         client,
         method,
         url,
         headers_tuple,
         encoded_body,
         attempt,
         started_at,
         status,
         resp_headers,
         resp_body
       ) do
    request_id = header_value(resp_headers, "x-request-id")
    duration_ms = System.monotonic_time(:millisecond) - started_at

    if client.on_response do
      client.on_response.(%{
        method: method,
        url: url,
        status: status,
        request_id: request_id,
        duration_ms: duration_ms
      })
    end

    cond do
      status in 200..299 ->
        decode_success(resp_body)

      Retry.retryable_status?(status) and attempt < client.retry.max_retries ->
        retry_after_ms =
          status == 429 && Retry.parse_retry_after(header_value(resp_headers, "retry-after"))

        sleep(Retry.backoff_delay_ms(attempt, client.retry, retry_after_ms || nil))

        do_request_with_retries(
          client,
          method,
          url,
          headers_tuple,
          encoded_body,
          attempt + 1,
          build_error(method, url, status, resp_body, request_id, retry_after_ms)
        )

      true ->
        retry_after_ms =
          status == 429 && Retry.parse_retry_after(header_value(resp_headers, "retry-after"))

        {:error, build_error(method, url, status, resp_body, request_id, retry_after_ms || nil)}
    end
  end

  defp decode_success(""), do: {:ok, nil}

  defp decode_success(resp_body) do
    case Synctera.JSON.decode(resp_body) do
      {:ok, decoded} -> {:ok, decoded}
      {:error, _reason} -> {:ok, nil}
    end
  end

  defp build_error(method, url, status, resp_body, request_id, retry_after_ms) do
    decoded_body =
      case Synctera.JSON.decode(resp_body) do
        {:ok, decoded} when is_map(decoded) -> decoded
        _ -> nil
      end

    retry_after_seconds = retry_after_ms && div(retry_after_ms, 1000)

    Error.from_response(
      status,
      method_to_string(method),
      url,
      decoded_body,
      request_id,
      retry_after_seconds
    )
  end

  defp method_to_string(:get), do: "GET"
  defp method_to_string(:post), do: "POST"
  defp method_to_string(:put), do: "PUT"
  defp method_to_string(:patch), do: "PATCH"
  defp method_to_string(:delete), do: "DELETE"

  defp httpc_method(:get), do: :get
  defp httpc_method(:post), do: :post
  defp httpc_method(:put), do: :put
  defp httpc_method(:patch), do: :patch
  defp httpc_method(:delete), do: :delete

  defp http_options(client) do
    [
      timeout: client.receive_timeout_ms,
      connect_timeout: min(client.receive_timeout_ms, 10_000),
      ssl: [
        verify: :verify_peer,
        cacerts: :public_key.cacerts_get(),
        depth: 4,
        customize_hostname_check: [match_fun: :public_key.pkix_verify_hostname_match_fun(:https)]
      ]
    ]
  end

  defp header_value(headers, key) do
    Enum.find_value(headers, fn {k, v} ->
      if String.downcase(to_string(k)) == key, do: to_string(v)
    end)
  end

  defp sleep(ms) when ms > 0, do: Process.sleep(ms)
  defp sleep(_), do: :ok

  @doc false
  # Safely encodes a value for interpolation into a URL path segment, used by
  # generated resource modules.
  @spec path_segment(term()) :: String.t()
  def path_segment(value), do: URI.encode_www_form(to_string(value))

  @doc false
  # Builds the query string, supporting list-valued params as repeated keys
  # (e.g. id: ["a", "b"] -> "?id=a&id=b"), used by generated resource modules.
  @spec query_string([{String.t(), term()}]) :: String.t()
  def query_string([]), do: ""

  def query_string(pairs) do
    parts =
      pairs
      |> Enum.flat_map(fn
        {_key, nil} -> []
        {_key, []} -> []
        {key, values} when is_list(values) -> Enum.map(values, &{key, &1})
        {key, value} -> [{key, value}]
      end)
      |> Enum.map(fn {key, value} ->
        URI.encode_www_form(key) <> "=" <> URI.encode_www_form(to_query_string(value))
      end)

    case parts do
      [] -> ""
      _ -> "?" <> Enum.join(parts, "&")
    end
  end

  defp to_query_string(value) when is_binary(value), do: value
  defp to_query_string(value) when is_atom(value), do: Atom.to_string(value)
  defp to_query_string(value) when is_integer(value), do: Integer.to_string(value)
  defp to_query_string(value) when is_float(value), do: Float.to_string(value)
  defp to_query_string(value) when is_boolean(value), do: to_string(value)
end
