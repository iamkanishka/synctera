defmodule Synctera.DeviceInfo do
  @moduledoc """
  Synctera expects a `Customer-Device-Info` header (JSON-encoded) on requests
  made "on behalf of" an end customer, or for internal batch operations
  (docs: "Need to Know" -> Customer Device Fingerprinting). `customer_id`
  must match the customer/business id referenced elsewhere in the request.
  """

  @enforce_keys [:customer_id, :ip_address]
  defstruct [:customer_id, :ip_address, :device_type, :user_agent]

  @type t :: %__MODULE__{
          customer_id: String.t(),
          ip_address: String.t(),
          device_type: String.t() | nil,
          user_agent: String.t() | nil
        }

  @doc "Builds the JSON string to send as the `Customer-Device-Info` header value."
  @spec header_value(t()) :: String.t()
  def header_value(%__MODULE__{} = info) do
    %{"customer_id" => info.customer_id, "ip_address" => info.ip_address}
    |> maybe_put("device_type", info.device_type)
    |> maybe_put("user_agent", info.user_agent)
    |> Synctera.JSON.encode!()
  end

  defp maybe_put(map, _key, nil), do: map
  defp maybe_put(map, key, value), do: Map.put(map, key, value)
end
