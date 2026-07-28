defmodule Synctera.JSON do
  @moduledoc """
  A small, dependency-free JSON encoder/decoder.

  This exists because `synctera` ships with zero runtime dependencies (see
  the "Design notes" section of the README) — it does not require callers to
  bring Jason or any other JSON library. It decodes objects into maps with
  string keys (never atoms, to avoid unbounded atom-table growth from
  server-controlled data), and encodes maps, lists, and the usual scalar
  types.

  Not a general-purpose replacement for Jason — it covers exactly what the
  Synctera API's JSON needs (UTF-8 text, standard escapes, RFC 8259 numbers)
  and nothing more.
  """

  @type json :: nil | boolean() | number() | binary() | [json()] | %{optional(binary()) => json()}

  @typedoc "Like `json/0`, but map keys may also be atoms (they get encoded as strings)."
  @type encodable ::
          nil
          | boolean()
          | number()
          | binary()
          | [encodable()]
          | %{optional(atom() | binary()) => encodable()}

  @doc "Encodes an Elixir term to a JSON binary. Map keys may be atoms or binaries."
  @spec encode(term()) :: {:ok, binary()} | {:error, Exception.t()}
  def encode(term) do
    {:ok, encode!(term)}
  rescue
    e -> {:error, e}
  end

  @doc "Like `encode/1` but raises on error."
  @spec encode!(encodable()) :: binary()
  def encode!(nil), do: "null"
  def encode!(true), do: "true"
  def encode!(false), do: "false"
  def encode!(term) when is_integer(term), do: Integer.to_string(term)

  def encode!(term) when is_float(term) do
    # Elixir's Float.to_string uses the shortest round-trippable
    # representation, which is what we want for JSON output.
    Float.to_string(term)
  end

  def encode!(term) when is_binary(term), do: encode_string(term)
  def encode!(term) when is_atom(term), do: encode_string(Atom.to_string(term))

  def encode!(term) when is_map(term) do
    inner =
      Enum.map_join(term, ",", fn {k, v} ->
        encode_string(key_to_string(k)) <> ":" <> encode!(v)
      end)

    "{" <> inner <> "}"
  end

  def encode!(term) when is_list(term) do
    inner = Enum.map_join(term, ",", &encode!/1)
    "[" <> inner <> "]"
  end

  def encode!(other) do
    raise ArgumentError, "Synctera.JSON cannot encode value: #{inspect(other)}"
  end

  defp key_to_string(k) when is_binary(k), do: k
  defp key_to_string(k) when is_atom(k), do: Atom.to_string(k)
  defp key_to_string(k), do: to_string(k)

  defp encode_string(bin) do
    escaped =
      bin
      |> String.to_charlist()
      |> Enum.map(&escape_char/1)
      |> IO.iodata_to_binary()

    "\"" <> escaped <> "\""
  end

  defp escape_char(?"), do: "\\\""
  defp escape_char(?\\), do: "\\\\"
  defp escape_char(?\n), do: "\\n"
  defp escape_char(?\r), do: "\\r"
  defp escape_char(?\t), do: "\\t"
  defp escape_char(?\b), do: "\\b"
  defp escape_char(?\f), do: "\\f"

  defp escape_char(c) when c < 0x20 do
    hex = c |> Integer.to_string(16) |> String.pad_leading(4, "0")
    "\\u" <> hex
  end

  defp escape_char(c), do: <<c::utf8>>

  # ---------------------------------------------------------------------
  # Decoding
  # ---------------------------------------------------------------------

  @doc "Decodes a JSON binary. Objects become maps with binary (string) keys."
  @spec decode(binary()) :: {:ok, json()} | {:error, term()}
  def decode(bin) when is_binary(bin) do
    case parse_value(skip_ws(bin)) do
      {:ok, value, rest} ->
        case skip_ws(rest) do
          "" -> {:ok, value}
          _ -> {:error, {:trailing_data, rest}}
        end

      {:error, _} = err ->
        err
    end
  rescue
    e -> {:error, e}
  end

  @doc "Like `decode/1` but raises on error."
  @spec decode!(binary()) :: json()
  def decode!(bin) do
    case decode(bin) do
      {:ok, value} -> value
      {:error, reason} -> raise ArgumentError, "invalid JSON: #{inspect(reason)}"
    end
  end

  defp skip_ws(<<c, rest::binary>>) when c in [?\s, ?\t, ?\n, ?\r], do: skip_ws(rest)
  defp skip_ws(bin), do: bin

  defp parse_value(<<"null", rest::binary>>), do: {:ok, nil, rest}
  defp parse_value(<<"true", rest::binary>>), do: {:ok, true, rest}
  defp parse_value(<<"false", rest::binary>>), do: {:ok, false, rest}
  defp parse_value(<<"\"", rest::binary>>), do: parse_string(rest, [])
  defp parse_value(<<"{", rest::binary>>), do: parse_object(skip_ws(rest), %{})
  defp parse_value(<<"[", rest::binary>>), do: parse_array(skip_ws(rest), [])

  defp parse_value(<<c, _::binary>> = bin) when c in ?0..?9 or c == ?-,
    do: parse_number(bin)

  defp parse_value(other), do: {:error, {:unexpected_token, other}}

  # ---- strings ----

  defp parse_string(<<"\"", rest::binary>>, acc) do
    {:ok, acc |> Enum.reverse() |> IO.iodata_to_binary(), rest}
  end

  defp parse_string(<<"\\", "\"", rest::binary>>, acc), do: parse_string(rest, [?" | acc])
  defp parse_string(<<"\\", "\\", rest::binary>>, acc), do: parse_string(rest, [?\\ | acc])
  defp parse_string(<<"\\", "/", rest::binary>>, acc), do: parse_string(rest, [?/ | acc])
  defp parse_string(<<"\\", "b", rest::binary>>, acc), do: parse_string(rest, [?\b | acc])
  defp parse_string(<<"\\", "f", rest::binary>>, acc), do: parse_string(rest, [?\f | acc])
  defp parse_string(<<"\\", "n", rest::binary>>, acc), do: parse_string(rest, [?\n | acc])
  defp parse_string(<<"\\", "r", rest::binary>>, acc), do: parse_string(rest, [?\r | acc])
  defp parse_string(<<"\\", "t", rest::binary>>, acc), do: parse_string(rest, [?\t | acc])

  defp parse_string(<<"\\", "u", hex::binary-size(4), rest::binary>>, acc) do
    case Integer.parse(hex, 16) do
      {high, ""} when high >= 0xD800 and high <= 0xDBFF ->
        # High surrogate — must be followed by a low surrogate.
        case rest do
          <<"\\u", hex2::binary-size(4), rest2::binary>> ->
            case Integer.parse(hex2, 16) do
              {low, ""} when low >= 0xDC00 and low <= 0xDFFF ->
                codepoint = 0x10000 + (high - 0xD800) * 0x400 + (low - 0xDC00)
                parse_string(rest2, [<<codepoint::utf8>> | acc])

              _ ->
                {:error, {:invalid_surrogate_pair, hex, hex2}}
            end

          _ ->
            {:error, {:unpaired_surrogate, hex}}
        end

      {code, ""} ->
        parse_string(rest, [<<code::utf8>> | acc])

      _ ->
        {:error, {:invalid_unicode_escape, hex}}
    end
  end

  defp parse_string(<<c::utf8, rest::binary>>, acc), do: parse_string(rest, [<<c::utf8>> | acc])
  defp parse_string(<<>>, _acc), do: {:error, :unterminated_string}

  # ---- numbers ----

  defp parse_number(bin) do
    {int_part, rest} = take_int(bin)
    {frac_part, rest} = take_frac(rest)
    {exp_part, rest} = take_exp(rest)

    text = int_part <> frac_part <> exp_part

    value =
      if frac_part == "" and exp_part == "" do
        String.to_integer(text)
      else
        String.to_float(normalize_float_text(text))
      end

    {:ok, value, rest}
  end

  # Erlang/Elixir float parsing requires a digit on both sides of the
  # decimal point and, if there's an exponent with no explicit fraction,
  # still needs ".0" inserted (e.g. "1e10" -> "1.0e10").
  defp normalize_float_text(text) do
    if String.contains?(text, ".") do
      text
    else
      case String.split(text, ~r/[eE]/, parts: 2) do
        [mantissa, exp] -> mantissa <> ".0e" <> exp
        [mantissa] -> mantissa <> ".0"
      end
    end
  end

  defp take_int(<<"-", rest::binary>>) do
    {digits, rest} = take_digits(rest)
    {"-" <> digits, rest}
  end

  defp take_int(bin), do: take_digits(bin)

  defp take_digits(bin), do: take_digits(bin, [])

  defp take_digits(<<c, rest::binary>>, acc) when c in ?0..?9,
    do: take_digits(rest, [c | acc])

  defp take_digits(bin, acc), do: {acc |> Enum.reverse() |> List.to_string(), bin}

  defp take_frac(<<".", rest::binary>>) do
    {digits, rest} = take_digits(rest)
    {"." <> digits, rest}
  end

  defp take_frac(bin), do: {"", bin}

  defp take_exp(<<e, rest::binary>>) when e in [?e, ?E] do
    {sign, rest} =
      case rest do
        <<s, r::binary>> when s in [?+, ?-] -> {<<s>>, r}
        _ -> {"", rest}
      end

    {digits, rest} = take_digits(rest)
    {"e" <> sign <> digits, rest}
  end

  defp take_exp(bin), do: {"", bin}

  # ---- objects ----

  defp parse_object(<<"}", rest::binary>>, acc), do: {:ok, acc, rest}

  defp parse_object(<<"\"", rest::binary>>, acc) do
    with {:ok, key, rest} <- parse_string(rest, []),
         rest = skip_ws(rest),
         <<":", rest::binary>> <- rest,
         {:ok, value, rest} <- parse_value(skip_ws(rest)) do
      acc = Map.put(acc, key, value)

      case skip_ws(rest) do
        <<",", rest::binary>> -> parse_object(skip_ws(rest), acc)
        <<"}", rest::binary>> -> {:ok, acc, rest}
        other -> {:error, {:expected_comma_or_close_brace, other}}
      end
    else
      {:error, _} = err -> err
      other -> {:error, {:malformed_object, other}}
    end
  end

  defp parse_object(other, _acc), do: {:error, {:expected_string_key, other}}

  # ---- arrays ----

  defp parse_array(<<"]", rest::binary>>, acc), do: {:ok, Enum.reverse(acc), rest}

  defp parse_array(bin, acc) do
    with {:ok, value, rest} <- parse_value(bin) do
      acc = [value | acc]

      case skip_ws(rest) do
        <<",", rest::binary>> -> parse_array(skip_ws(rest), acc)
        <<"]", rest::binary>> -> {:ok, Enum.reverse(acc), rest}
        other -> {:error, {:expected_comma_or_close_bracket, other}}
      end
    end
  end
end
