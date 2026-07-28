defmodule Synctera.WebhookTest do
  use ExUnit.Case, async: true

  alias Synctera.{Webhook, WebhookSignatureError}

  defp sign(secret, timestamp, payload) do
    :crypto.mac(:hmac, :sha256, secret, timestamp <> "." <> payload)
    |> Base.encode16(case: :lower)
  end

  test "accepts a validly signed, fresh payload" do
    secret = "whsec_test"
    payload = ~s({"event":"CUSTOMER.CREATED","id":"abc123"})
    ts = System.system_time(:second) |> Integer.to_string()
    sig = sign(secret, ts, payload)

    assert Webhook.verify(
             payload: payload,
             signature_header: sig,
             timestamp_header: ts,
             secret: secret
           ) == :ok
  end

  test "rejects a signature computed with the wrong secret" do
    payload = ~s({"event":"X"})
    ts = System.system_time(:second) |> Integer.to_string()
    sig = sign("wrong_secret", ts, payload)

    assert {:error, %WebhookSignatureError{}} =
             Webhook.verify(
               payload: payload,
               signature_header: sig,
               timestamp_header: ts,
               secret: "real_secret"
             )
  end

  test "rejects a tampered payload" do
    secret = "whsec_test"
    ts = System.system_time(:second) |> Integer.to_string()
    sig = sign(secret, ts, ~s({"id":"original"}))

    assert {:error, %WebhookSignatureError{}} =
             Webhook.verify(
               payload: ~s({"id":"tampered"}),
               signature_header: sig,
               timestamp_header: ts,
               secret: secret
             )
  end

  test "rejects a stale timestamp outside the tolerance window" do
    secret = "whsec_test"
    payload = ~s({"id":"abc"})
    stale_ts = (System.system_time(:second) - 3600) |> Integer.to_string()
    sig = sign(secret, stale_ts, payload)

    assert {:error, %WebhookSignatureError{message: message}} =
             Webhook.verify(
               payload: payload,
               signature_header: sig,
               timestamp_header: stale_ts,
               secret: secret,
               tolerance_seconds: 300
             )

    assert message =~ "tolerance"
  end

  test "accepts the previous secret during rotation" do
    payload = ~s({"id":"abc"})
    ts = System.system_time(:second) |> Integer.to_string()
    sig = sign("old_secret", ts, payload)

    assert Webhook.verify(
             payload: payload,
             signature_header: sig,
             timestamp_header: ts,
             secret: "new_secret",
             previous_secret: "old_secret"
           ) == :ok
  end

  test "accepts either of two comma-separated signatures" do
    secret = "whsec_test"
    payload = ~s({"id":"abc"})
    ts = System.system_time(:second) |> Integer.to_string()
    current = sign(secret, ts, payload)
    bogus = String.duplicate("0", 64)

    assert Webhook.verify(
             payload: payload,
             signature_header: "#{bogus}, #{current}",
             timestamp_header: ts,
             secret: secret
           ) == :ok
  end

  test "rejects missing headers" do
    assert {:error, %WebhookSignatureError{}} =
             Webhook.verify(
               payload: "x",
               signature_header: "",
               timestamp_header: "123",
               secret: "s"
             )

    assert {:error, %WebhookSignatureError{}} =
             Webhook.verify(
               payload: "x",
               signature_header: "abc",
               timestamp_header: "",
               secret: "s"
             )
  end

  test "verify!/1 raises on failure and returns :ok on success" do
    secret = "whsec_test"
    payload = ~s({"id":"abc"})
    ts = System.system_time(:second) |> Integer.to_string()
    sig = sign(secret, ts, payload)

    assert Webhook.verify!(
             payload: payload,
             signature_header: sig,
             timestamp_header: ts,
             secret: secret
           ) == :ok

    assert_raise WebhookSignatureError, fn ->
      Webhook.verify!(
        payload: payload,
        signature_header: "bad",
        timestamp_header: ts,
        secret: secret
      )
    end
  end

  test "valid?/1 returns a plain boolean" do
    secret = "whsec_test"
    payload = ~s({"id":"abc"})
    ts = System.system_time(:second) |> Integer.to_string()
    sig = sign(secret, ts, payload)

    assert Webhook.valid?(
             payload: payload,
             signature_header: sig,
             timestamp_header: ts,
             secret: secret
           )

    refute Webhook.valid?(
             payload: payload,
             signature_header: "bad",
             timestamp_header: ts,
             secret: secret
           )
  end
end
