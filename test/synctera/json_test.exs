defmodule Synctera.JSONTest do
  use ExUnit.Case, async: true

  alias Synctera.JSON

  describe "decode/1" do
    test "decodes scalars" do
      assert JSON.decode("null") == {:ok, nil}
      assert JSON.decode("true") == {:ok, true}
      assert JSON.decode("false") == {:ok, false}
      assert JSON.decode("42") == {:ok, 42}
      assert JSON.decode("-42") == {:ok, -42}
      assert JSON.decode("3.14") == {:ok, 3.14}
      assert JSON.decode(~S("hello")) == {:ok, "hello"}
      assert JSON.decode(~S("")) == {:ok, ""}
    end

    test "decodes numbers with exponents" do
      assert {:ok, 1.0e10} = JSON.decode("1e10")
      assert {:ok, 2.5e-3} = JSON.decode("2.5e-3")
      assert {:ok, 100} = JSON.decode("100")
    end

    test "decodes nested objects and arrays" do
      assert JSON.decode(~S({"a":1,"b":[1,2,3],"c":{"d":"e"}})) ==
               {:ok, %{"a" => 1, "b" => [1, 2, 3], "c" => %{"d" => "e"}}}
    end

    test "decodes standard string escapes" do
      assert JSON.decode(~S("line1\nline2\ttab\"quote")) == {:ok, "line1\nline2\ttab\"quote"}
    end

    test "decodes unicode escapes including surrogate pairs" do
      assert JSON.decode(~S("caf\u00e9")) == {:ok, "café"}
      assert JSON.decode(~S("\ud83d\ude00")) == {:ok, "😀"}
    end

    test "decodes an empty object and empty array" do
      assert JSON.decode("{}") == {:ok, %{}}
      assert JSON.decode("[]") == {:ok, []}
    end

    test "returns an error for malformed JSON" do
      assert {:error, _} = JSON.decode("{invalid")
      assert {:error, _} = JSON.decode("[1,2,")
      assert {:error, _} = JSON.decode(~S("unterminated))
    end

    test "returns an error for trailing data" do
      assert {:error, _} = JSON.decode(~S({"a":1} garbage))
    end
  end

  describe "encode/1" do
    test "encodes scalars" do
      assert JSON.encode!(nil) == "null"
      assert JSON.encode!(true) == "true"
      assert JSON.encode!(false) == "false"
      assert JSON.encode!(42) == "42"
      assert JSON.encode!("hello") == ~S("hello")
    end

    test "encodes maps with atom or string keys" do
      assert JSON.encode!(%{"a" => 1}) == ~S({"a":1})
      assert JSON.encode!(%{a: 1}) == ~S({"a":1})
    end

    test "encodes lists" do
      assert JSON.encode!([1, "two", nil, true]) == ~S([1,"two",null,true])
    end

    test "escapes special characters in strings" do
      assert JSON.encode!("line1\nline2") == ~S("line1\nline2")
      assert JSON.encode!(~s(has "quotes")) == ~S("has \"quotes\"")
    end

    test "round-trips unicode correctly" do
      original = %{"emoji" => "😀", "accented" => "café"}
      encoded = JSON.encode!(original)
      assert {:ok, ^original} = JSON.decode(encoded)
    end
  end

  test "round-trips a realistic nested payload" do
    payload = %{
      "id" => "person_123",
      "first_name" => "Ada",
      "balance" => 1050.75,
      "tags" => ["vip", "verified"],
      "metadata" => %{"source" => "api", "verified" => true, "notes" => nil}
    }

    assert {:ok, encoded} = JSON.encode(payload)
    assert {:ok, ^payload} = JSON.decode(encoded)
  end
end
