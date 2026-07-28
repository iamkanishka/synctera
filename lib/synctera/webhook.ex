defmodule Synctera.Webhook do
  @moduledoc """
  Verifies Synctera webhook deliveries, signed with HMAC-SHA256 over
  `"\#{timestamp}.\#{body}"` (docs: Webhooks guide). Supports two signatures
  during secret rotation and a configurable replay window.
  """

  alias Synctera.WebhookSignatureError

  @default_tolerance_seconds 300

  @type verify_opts :: [
          payload: binary(),
          signature_header: String.t(),
          timestamp_header: String.t(),
          secret: String.t(),
          previous_secret: String.t() | nil,
          tolerance_seconds: non_neg_integer(),
          now: (-> integer())
        ]

  @doc """
  Verifies a webhook delivery. Returns `:ok` or `{:error, %Synctera.WebhookSignatureError{}}`.

  `payload` must be the raw request body exactly as received — do not decode
  it before verifying.
  """
  @spec verify(verify_opts()) :: :ok | {:error, WebhookSignatureError.t()}
  def verify(opts) do
    payload = Keyword.fetch!(opts, :payload)
    signature_header = Keyword.get(opts, :signature_header, "")
    timestamp_header = Keyword.get(opts, :timestamp_header, "")
    secret = Keyword.fetch!(opts, :secret)
    previous_secret = Keyword.get(opts, :previous_secret)
    tolerance = Keyword.get(opts, :tolerance_seconds, @default_tolerance_seconds)
    now_fn = Keyword.get(opts, :now, fn -> System.system_time(:second) end)

    with :ok <- check_present(signature_header, "missing signature header"),
         :ok <- check_present(timestamp_header, "missing timestamp header"),
         {:ok, ts} <- parse_timestamp(timestamp_header),
         :ok <- check_freshness(ts, now_fn.(), tolerance) do
      expected_current = compute_signature(secret, timestamp_header, payload)

      expected_previous =
        previous_secret && compute_signature(previous_secret, timestamp_header, payload)

      candidates =
        signature_header
        |> String.split(",")
        |> Enum.map(&String.trim/1)
        |> Enum.reject(&(&1 == ""))

      matched? =
        Enum.any?(candidates, fn candidate ->
          secure_equal_hex?(candidate, expected_current) ||
            (expected_previous && secure_equal_hex?(candidate, expected_previous))
        end)

      if matched? do
        :ok
      else
        {:error, %WebhookSignatureError{message: "signature does not match the expected value"}}
      end
    end
  end

  @doc "Like `verify/1` but raises `Synctera.WebhookSignatureError` on failure."
  @spec verify!(verify_opts()) :: :ok
  def verify!(opts) do
    case verify(opts) do
      :ok -> :ok
      {:error, error} -> raise error
    end
  end

  @doc "Non-raising, non-error-tuple convenience wrapper: returns a plain boolean."
  @spec valid?(verify_opts()) :: boolean()
  def valid?(opts), do: verify(opts) == :ok

  defp check_present("", message), do: {:error, %WebhookSignatureError{message: message}}
  defp check_present(_, _), do: :ok

  defp parse_timestamp(header) do
    case Integer.parse(header) do
      {seconds, ""} -> {:ok, seconds}
      _ -> {:error, %WebhookSignatureError{message: "timestamp header is not a valid number"}}
    end
  end

  defp check_freshness(ts, now, tolerance) do
    age = abs(now - ts)

    if age > tolerance do
      {:error,
       %WebhookSignatureError{
         message:
           "timestamp is outside the allowed tolerance (#{age}s old, limit #{tolerance}s); possible replay"
       }}
    else
      :ok
    end
  end

  defp compute_signature(secret, timestamp, payload) do
    :crypto.mac(:hmac, :sha256, secret, timestamp <> "." <> payload)
    |> Base.encode16(case: :lower)
  end

  defp secure_equal_hex?(a, b) when is_binary(a) and is_binary(b) do
    case {Base.decode16(a, case: :mixed), Base.decode16(b, case: :mixed)} do
      {{:ok, a_bin}, {:ok, b_bin}} when byte_size(a_bin) > 0 ->
        secure_compare(a_bin, b_bin)

      _ ->
        false
    end
  end

  # Constant-time comparison — avoid leaking timing information about how
  # many leading bytes matched.
  defp secure_compare(a, b) when byte_size(a) != byte_size(b), do: false

  defp secure_compare(a, b) do
    a
    |> :binary.bin_to_list()
    |> Enum.zip(:binary.bin_to_list(b))
    |> Enum.reduce(0, fn {x, y}, acc -> Bitwise.bor(acc, Bitwise.bxor(x, y)) end)
    |> Kernel.==(0)
  end
end
