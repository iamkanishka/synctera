defmodule Synctera.Client do
  @moduledoc """
  Holds configuration for talking to the Synctera API. Construct one with
  `new/1` and pass it as the first argument to every `Synctera.*` resource
  function, per Elixir convention (cf. `Ecto.Repo`, `Req.Request`).
  """

  @enforce_keys [:api_key]
  defstruct api_key: nil,
            base_url: nil,
            environment: :sandbox,
            receive_timeout_ms: 30_000,
            retry: %Synctera.Retry{},
            auto_generate_ledger_idempotency_keys: false,
            default_device_info: nil,
            default_headers: [],
            on_response: nil

  @type environment :: :sandbox | :t_minus_10 | :production

  @type t :: %__MODULE__{
          api_key: String.t(),
          base_url: String.t(),
          environment: environment(),
          receive_timeout_ms: pos_integer(),
          retry: Synctera.Retry.t(),
          auto_generate_ledger_idempotency_keys: boolean(),
          default_device_info: Synctera.DeviceInfo.t() | nil,
          default_headers: [{String.t(), String.t()}],
          on_response: (map() -> any()) | nil
        }

  @base_urls %{
    sandbox: "https://api-sandbox.synctera.com/v0",
    t_minus_10: "https://api-tmns10.synctera.com/v0",
    production: "https://api.synctera.com/v0"
  }

  @doc """
  Builds a new client.

  ## Options

    * `:api_key` — required unless the `SYNCTERA_API_KEY` environment
      variable is set.
    * `:environment` — `:sandbox` (default), `:t_minus_10`, or `:production`.
    * `:base_url` — overrides the environment-derived base URL entirely
      (e.g. for a mock server in tests).
    * `:receive_timeout_ms` — default `30_000`.
    * `:retry` — a `%Synctera.Retry{}` struct, or a keyword list of its fields.
    * `:auto_generate_ledger_idempotency_keys` — default `false`. See
      `Synctera.Idempotency` for why this is opt-in.
    * `:default_device_info` — a `%Synctera.DeviceInfo{}` attached to every
      request unless overridden per-call.
    * `:default_headers` — extra headers merged into every request.
    * `:on_response` — a 1-arity function called after every response with a
      map of `%{method:, url:, status:, request_id:, duration_ms:}`, useful
      for logging/metrics.

  Raises `Synctera.UsageError` if no API key is available.
  """
  @spec new(keyword()) :: t()
  def new(opts \\ []) do
    api_key = Keyword.get(opts, :api_key) || System.get_env("SYNCTERA_API_KEY")

    unless api_key do
      raise Synctera.UsageError,
        message: "an API key is required; pass api_key: \"...\" or set SYNCTERA_API_KEY"
    end

    environment = Keyword.get(opts, :environment, :sandbox)
    base_url = Keyword.get(opts, :base_url) || Map.fetch!(@base_urls, environment)

    retry =
      case Keyword.get(opts, :retry, %Synctera.Retry{}) do
        %Synctera.Retry{} = r -> r
        kw when is_list(kw) -> struct(Synctera.Retry, kw)
      end

    %__MODULE__{
      api_key: api_key,
      base_url: base_url,
      environment: environment,
      receive_timeout_ms: Keyword.get(opts, :receive_timeout_ms, 30_000),
      retry: retry,
      auto_generate_ledger_idempotency_keys:
        Keyword.get(opts, :auto_generate_ledger_idempotency_keys, false),
      default_device_info: Keyword.get(opts, :default_device_info),
      default_headers: Keyword.get(opts, :default_headers, []),
      on_response: Keyword.get(opts, :on_response)
    }
  end
end
