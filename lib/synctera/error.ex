defmodule Synctera.Error do
  @moduledoc """
  Raised/returned for non-2xx responses from the Synctera API.

  Functions in `Synctera.*` resource modules return `{:error, %Synctera.Error{}}`
  in their non-bang form, and raise this struct (it implements the `Exception`
  behaviour) in their bang (`!`) form.
  """

  defexception [:status, :message, :code, :body, :request_id, :url, :method, :retry_after]

  @type t :: %__MODULE__{
          status: pos_integer(),
          message: String.t(),
          code: String.t() | nil,
          body: map() | nil,
          request_id: String.t() | nil,
          url: String.t(),
          method: String.t(),
          retry_after: non_neg_integer() | nil
        }

  @impl true
  def message(%__MODULE__{} = e) do
    base = "synctera: #{e.method} #{e.url} -> #{e.status} #{e.message}"
    if e.request_id, do: base <> " (request_id=#{e.request_id})", else: base
  end

  @doc "Builds a `Synctera.Error` from an HTTP status, decoded body, and request context."
  @spec from_response(
          pos_integer(),
          String.t(),
          String.t(),
          map() | nil,
          String.t() | nil,
          non_neg_integer() | nil
        ) ::
          t()
  def from_response(status, method, url, body, request_id, retry_after \\ nil) do
    %__MODULE__{
      status: status,
      message: message_from_body(body) || http_status_text(status),
      code: code_from_body(body),
      body: body,
      request_id: request_id,
      url: url,
      method: method,
      retry_after: retry_after
    }
  end

  defp message_from_body(body) when is_map(body), do: body["message"]
  defp message_from_body(_), do: nil

  defp code_from_body(body) when is_map(body), do: body["code"]
  defp code_from_body(_), do: nil

  @doc "True for a 400 Bad Request response."
  @spec bad_request?(term()) :: boolean()
  def bad_request?(%__MODULE__{status: 400}), do: true
  def bad_request?(_), do: false

  @doc "True for a 401 Unauthorized response."
  @spec authentication_error?(term()) :: boolean()
  def authentication_error?(%__MODULE__{status: 401}), do: true
  def authentication_error?(_), do: false

  @doc "True for a 403 Forbidden response."
  @spec permission_error?(term()) :: boolean()
  def permission_error?(%__MODULE__{status: 403}), do: true
  def permission_error?(_), do: false

  @doc "True for a 404 Not Found response."
  @spec not_found?(term()) :: boolean()
  def not_found?(%__MODULE__{status: 404}), do: true
  def not_found?(_), do: false

  @doc """
  True for a 409 Conflict response. This includes Synctera's
  IDEMPOTENCY_CONCURRENT_USE conflicts on money-movement endpoints.
  """
  @spec conflict?(term()) :: boolean()
  def conflict?(%__MODULE__{status: 409}), do: true
  def conflict?(_), do: false

  @doc """
  True for a 422 Unprocessable Entity response. This includes Synctera's
  IDEMPOTENCY_INVALID_REUSE errors.
  """
  @spec validation_error?(term()) :: boolean()
  def validation_error?(%__MODULE__{status: 422}), do: true
  def validation_error?(_), do: false

  @doc """
  True for a 429 Too Many Requests response. The client already retries
  these internally up to the configured retry limit.
  """
  @spec rate_limited?(term()) :: boolean()
  def rate_limited?(%__MODULE__{status: 429}), do: true
  def rate_limited?(_), do: false

  @doc "True for any 5xx response."
  @spec server_error?(term()) :: boolean()
  def server_error?(%__MODULE__{status: status}) when status >= 500, do: true
  def server_error?(_), do: false

  defp http_status_text(400), do: "Bad Request"
  defp http_status_text(401), do: "Unauthorized"
  defp http_status_text(403), do: "Forbidden"
  defp http_status_text(404), do: "Not Found"
  defp http_status_text(409), do: "Conflict"
  defp http_status_text(422), do: "Unprocessable Entity"
  defp http_status_text(429), do: "Too Many Requests"
  defp http_status_text(status) when status >= 500, do: "Server Error"
  defp http_status_text(status), do: "HTTP #{status}"
end

defmodule Synctera.UsageError do
  @moduledoc """
  Raised for client-side programmer errors (e.g. missing a required
  idempotency key on a ledger endpoint) — it never reaches the network.
  """

  defexception [:message]

  @type t :: %__MODULE__{message: String.t()}
end

defmodule Synctera.WebhookSignatureError do
  @moduledoc """
  Raised by `Synctera.Webhook.verify!/1` when a webhook delivery's signature
  is missing, malformed, expired, or does not match.
  """

  defexception [:message]

  @type t :: %__MODULE__{message: String.t()}
end
