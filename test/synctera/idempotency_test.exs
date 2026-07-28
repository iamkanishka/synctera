defmodule Synctera.IdempotencyTest do
  use ExUnit.Case, async: true

  alias Synctera.{Idempotency, UsageError}

  @uuid_v4_regex ~r/^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/

  test "none tier with no supplied key returns nil" do
    assert Idempotency.resolve_key(:none, nil) == nil
  end

  test "none tier with a supplied key raises UsageError" do
    assert_raise UsageError, fn -> Idempotency.resolve_key(:none, "abc") end
  end

  test "standard tier auto-generates a key when none supplied" do
    key = Idempotency.resolve_key(:standard, nil)
    assert key =~ @uuid_v4_regex
  end

  test "standard tier passes through a supplied key" do
    assert Idempotency.resolve_key(:standard, "my-key") == "my-key"
  end

  test "ledger tier requires a key by default" do
    assert_raise UsageError, ~r/money-movement/, fn ->
      Idempotency.resolve_key(:ledger, nil, false)
    end
  end

  test "ledger tier passes through a supplied key" do
    assert Idempotency.resolve_key(:ledger, "op-123", false) == "op-123"
  end

  test "ledger tier auto-generates only when opted in" do
    key = Idempotency.resolve_key(:ledger, nil, true)
    assert key =~ @uuid_v4_regex
  end

  test "generate_key/0 produces unique, correctly-shaped UUIDs" do
    keys = for _ <- 1..20, do: Idempotency.generate_key()
    assert Enum.all?(keys, &(&1 =~ @uuid_v4_regex))
    assert length(Enum.uniq(keys)) == 20
  end
end
