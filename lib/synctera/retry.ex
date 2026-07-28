defmodule Synctera.Retry do
  @moduledoc """
  Retry policy for 429 and 5xx responses — the only statuses Synctera's docs
  confirm are never served from their idempotency cache, and so are always
  safe to retry without risking a duplicate side effect.
  """

  defstruct max_retries: 2, base_delay_ms: 250, max_delay_ms: 8_000

  @type t :: %__MODULE__{
          max_retries: non_neg_integer(),
          base_delay_ms: non_neg_integer(),
          max_delay_ms: non_neg_integer()
        }

  @doc "True for status codes Synctera's idempotency layer never caches, so they're always safe to retry."
  @spec retryable_status?(pos_integer()) :: boolean()
  def retryable_status?(429), do: true
  def retryable_status?(status) when status >= 500, do: true
  def retryable_status?(_), do: false

  @doc """
  Computes the delay in milliseconds before the next retry attempt (0-indexed),
  using exponential backoff with jitter, unless an explicit `retry_after_ms`
  (from a `Retry-After` header) is given, in which case that takes priority.
  """
  @spec backoff_delay_ms(non_neg_integer(), t(), non_neg_integer() | nil) :: non_neg_integer()
  def backoff_delay_ms(_attempt, _config, retry_after_ms) when is_integer(retry_after_ms),
    do: retry_after_ms

  def backoff_delay_ms(attempt, %__MODULE__{} = config, nil) do
    exponential = min(config.base_delay_ms * :math.pow(2, attempt), config.max_delay_ms)
    jitter = :rand.uniform() * exponential * 0.25
    trunc(exponential + jitter)
  end

  @doc """
  Parses a `Retry-After` header value, which may be either a number of
  seconds or an HTTP-date, into milliseconds. Returns `nil` if the header is
  absent or unparsable.
  """
  @spec parse_retry_after(String.t() | nil) :: non_neg_integer() | nil
  def parse_retry_after(nil), do: nil
  def parse_retry_after(""), do: nil

  def parse_retry_after(header) when is_binary(header) do
    case Integer.parse(header) do
      {seconds, ""} ->
        max(seconds, 0) * 1000

      _ ->
        parse_http_date_retry_after(header)
    end
  end

  defp parse_http_date_retry_after(header) do
    case :httpd_util.convert_request_date(String.to_charlist(header)) do
      :bad_date ->
        nil

      erl_datetime ->
        target_seconds = :calendar.datetime_to_gregorian_seconds(erl_datetime)
        now_seconds = :calendar.datetime_to_gregorian_seconds(:calendar.universal_time())
        max(target_seconds - now_seconds, 0) * 1000
    end
  end
end
