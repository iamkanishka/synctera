defmodule Synctera.RetryTest do
  use ExUnit.Case, async: true

  alias Synctera.Retry

  describe "retryable_status?/1" do
    test "true for 429 and 5xx" do
      assert Retry.retryable_status?(429)
      assert Retry.retryable_status?(500)
      assert Retry.retryable_status?(503)
    end

    test "false for other 4xx" do
      refute Retry.retryable_status?(400)
      refute Retry.retryable_status?(401)
      refute Retry.retryable_status?(404)
      refute Retry.retryable_status?(409)
      refute Retry.retryable_status?(422)
    end
  end

  describe "backoff_delay_ms/3" do
    test "grows roughly exponentially and caps at max_delay_ms" do
      config = %Retry{max_retries: 5, base_delay_ms: 100, max_delay_ms: 1_000}
      d0 = Retry.backoff_delay_ms(0, config, nil)
      d1 = Retry.backoff_delay_ms(1, config, nil)
      d2 = Retry.backoff_delay_ms(2, config, nil)

      assert d0 >= config.base_delay_ms
      assert d1 > d0 * 0.9
      assert d2 <= trunc(config.max_delay_ms * 1.25) + 1
    end

    test "an explicit retry_after_ms takes priority over computed backoff" do
      assert Retry.backoff_delay_ms(3, %Retry{}, 5_000) == 5_000
    end
  end

  describe "parse_retry_after/1" do
    test "parses a numeric seconds value" do
      assert Retry.parse_retry_after("2") == 2_000
    end

    test "parses an HTTP-date value" do
      future = :calendar.universal_time() |> shift_seconds(10) |> format_http_date()
      ms = Retry.parse_retry_after(future)
      assert ms > 8_000 and ms < 12_000
    end

    test "returns nil for nil, empty, or garbage input" do
      assert Retry.parse_retry_after(nil) == nil
      assert Retry.parse_retry_after("") == nil
      assert Retry.parse_retry_after("not-a-value") == nil
    end
  end

  defp shift_seconds(datetime, seconds) do
    datetime
    |> :calendar.datetime_to_gregorian_seconds()
    |> Kernel.+(seconds)
    |> :calendar.gregorian_seconds_to_datetime()
  end

  defp format_http_date({{y, mo, d}, {h, mi, s}}) do
    day_name = Enum.at(~w(Mon Tue Wed Thu Fri Sat Sun), :calendar.day_of_the_week(y, mo, d) - 1)
    month_name = Enum.at(~w(Jan Feb Mar Apr May Jun Jul Aug Sep Oct Nov Dec), mo - 1)

    :io_lib.format("~s, ~2..0B ~s ~4..0B ~2..0B:~2..0B:~2..0B GMT", [
      day_name,
      d,
      month_name,
      y,
      h,
      mi,
      s
    ])
    |> IO.iodata_to_binary()
  end
end
