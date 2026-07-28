defmodule Synctera.Idempotency do
  @moduledoc """
  Synctera has two distinct idempotency behaviors (docs: "Need to Know" ->
  Idempotency):

    * `:standard` — the key is optional. A repeated request with the same
      key returns the original cached response (incl. status code) for 7
      days. Safe to auto-generate and auto-retry.

    * `:ledger` — applies to money-movement endpoints (ACH, wires, internal
      transfers, and anything else that posts to the ledger). The key is
      REQUIRED — Synctera returns 400 if it's missing. A repeat with the
      same key is NEVER served from cache: it's rejected with 409
      (IDEMPOTENCY_CONCURRENT_USE) or 422 (IDEMPOTENCY_INVALID_REUSE), and
      keys are retained indefinitely per resource. Because a silent retry
      here fails loudly by design instead of replaying safely, this client
      does not auto-generate keys for ledger calls unless the caller opts
      in via `auto_generate_ledger_idempotency_keys: true` on the client.
  """

  import Bitwise

  @type tier :: :none | :standard | :ledger

  @doc "Generates a random UUID v4 string, suitable as an idempotency key."
  @spec generate_key() :: String.t()
  def generate_key do
    <<a::32, b::16, _skip_ver::4, c::12, _skip_var::2, d::14, e::48>> =
      :crypto.strong_rand_bytes(16)

    version = 4
    variant = 2

    Enum.join(
      [
        int_to_hex(a, 8),
        int_to_hex(b, 4),
        int_to_hex(version <<< 12 ||| c, 4),
        int_to_hex(variant <<< 14 ||| d, 4),
        int_to_hex(e, 12)
      ],
      "-"
    )
  end

  defp int_to_hex(int, width) do
    int |> Integer.to_string(16) |> String.downcase() |> String.pad_leading(width, "0")
  end

  @doc """
  Resolves the `Idempotency-Key` header value to send, given the endpoint's
  tier, an optional caller-supplied key, and whether the client is
  configured to auto-generate keys for ledger endpoints.

  Raises `Synctera.UsageError` if a key is required but neither supplied nor
  auto-generatable, or if a key was supplied for a `:none`-tier endpoint.
  """
  @spec resolve_key(tier(), String.t() | nil, boolean()) :: String.t() | nil
  def resolve_key(tier, supplied_key, auto_generate_for_ledger? \\ false)

  def resolve_key(:none, nil, _), do: nil

  def resolve_key(:none, _supplied_key, _) do
    raise Synctera.UsageError,
      message: "an idempotency key was supplied for an endpoint that does not accept one"
  end

  def resolve_key(:standard, nil, _), do: generate_key()
  def resolve_key(:standard, supplied_key, _), do: supplied_key

  def resolve_key(:ledger, supplied_key, _) when is_binary(supplied_key), do: supplied_key
  def resolve_key(:ledger, nil, true), do: generate_key()

  def resolve_key(:ledger, nil, false) do
    raise Synctera.UsageError,
      message: """
      this is a money-movement (ledger) endpoint. Synctera requires an Idempotency-Key on \
      every request and treats key reuse as a conflict rather than a safe replay, so this \
      client will not silently mint one for you. Pass `idempotency_key: key` in the request \
      params, generated once per logical operation and reused only when retrying that exact \
      same operation. If you understand the tradeoff and want the client to generate one per \
      call automatically, construct it with `auto_generate_ledger_idempotency_keys: true`.\
      """
  end
end
