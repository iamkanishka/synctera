defmodule Synctera.Test.MockServer do
  @moduledoc """
  A tiny local HTTP/1.1 server for tests, built on raw `:gen_tcp`. Each
  connection is handled by calling the configured `handler` function with
  `{method, path, headers, body}` and sending back whatever
  `{status, headers, body}` it returns.

  Exists so the test suite doesn't depend on external network reachability
  (this sandbox's egress proxy rejects Erlang's HTTP/1.1-only TLS client for
  outbound HTTPS — a sandbox-specific quirk unrelated to real deployments,
  confirmed by testing against multiple external hosts while `curl` from the
  same sandbox succeeds fine). Loopback traffic isn't affected by that proxy,
  so this gives fully deterministic, fast tests.
  """

  @doc """
  Starts a mock server on an ephemeral local port. `handler` is called for
  each request as `handler.(method, path, headers, body)` and must return
  `{status, headers, body}` where `headers` is a list of `{key, value}`
  string pairs and `body` is a binary.

  Returns `{:ok, base_url, pid}`. Call `stop/1` with the pid when done.
  """
  @spec start(({String.t(), String.t(), [{String.t(), String.t()}], binary()} ->
                 {pos_integer(), list(), binary()})) ::
          {:ok, String.t(), pid()}
  def start(handler) when is_function(handler, 4) do
    {:ok, listen_socket} =
      :gen_tcp.listen(0, [:binary, packet: :raw, active: false, reuseaddr: true])

    {:ok, port} = :inet.port(listen_socket)

    pid =
      spawn(fn ->
        accept_loop(listen_socket, handler)
      end)

    {:ok, "http://127.0.0.1:#{port}", pid}
  end

  @spec stop(pid()) :: :ok
  def stop(pid) do
    Process.exit(pid, :kill)
    :ok
  end

  defp accept_loop(listen_socket, handler) do
    case :gen_tcp.accept(listen_socket, 200) do
      {:ok, socket} ->
        spawn(fn -> handle_connection(socket, handler) end)
        accept_loop(listen_socket, handler)

      {:error, :timeout} ->
        accept_loop(listen_socket, handler)

      {:error, :closed} ->
        :ok
    end
  end

  defp handle_connection(socket, handler) do
    case read_request(socket) do
      {:ok, method, path, headers, body} ->
        {status, resp_headers, resp_body} = handler.(method, path, headers, body)
        send_response(socket, status, resp_headers, resp_body)

      {:error, _reason} ->
        :ok
    end

    :gen_tcp.close(socket)
  end

  defp read_request(socket) do
    with {:ok, request_line} <- recv_line(socket),
         [method, path, _version] <- String.split(request_line, " ", parts: 3),
         {:ok, headers} <- recv_headers(socket, []),
         {:ok, body} <- recv_body(socket, headers) do
      {:ok, method, path, headers, body}
    else
      _ -> {:error, :malformed_request}
    end
  end

  defp recv_line(socket, acc \\ "") do
    case :gen_tcp.recv(socket, 1, 5000) do
      {:ok, "\n"} -> {:ok, String.trim_trailing(acc, "\r")}
      {:ok, char} -> recv_line(socket, acc <> char)
      {:error, reason} -> {:error, reason}
    end
  end

  defp recv_headers(socket, acc) do
    case recv_line(socket) do
      {:ok, ""} ->
        {:ok, Enum.reverse(acc)}

      {:ok, line} ->
        case String.split(line, ":", parts: 2) do
          [key, value] -> recv_headers(socket, [{String.trim(key), String.trim(value)} | acc])
          _ -> recv_headers(socket, acc)
        end

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp recv_body(socket, headers) do
    content_length =
      Enum.find_value(headers, 0, fn {k, v} ->
        if String.downcase(k) == "content-length", do: String.to_integer(v)
      end)

    if content_length > 0 do
      :gen_tcp.recv(socket, content_length, 5000)
    else
      {:ok, ""}
    end
  end

  defp send_response(socket, status, headers, body) do
    status_line = "HTTP/1.1 #{status} #{status_text(status)}\r\n"

    headers =
      headers ++
        [
          {"content-length", Integer.to_string(byte_size(body))},
          {"connection", "close"}
        ]

    header_lines =
      Enum.map_join(headers, fn {k, v} -> "#{k}: #{v}\r\n" end)

    :gen_tcp.send(socket, status_line <> header_lines <> "\r\n" <> body)
  end

  defp status_text(200), do: "OK"
  defp status_text(201), do: "Created"
  defp status_text(204), do: "No Content"
  defp status_text(400), do: "Bad Request"
  defp status_text(404), do: "Not Found"
  defp status_text(409), do: "Conflict"
  defp status_text(422), do: "Unprocessable Entity"
  defp status_text(429), do: "Too Many Requests"
  defp status_text(503), do: "Service Unavailable"
  defp status_text(_), do: "Unknown"
end
