defmodule Synctera.PaginationTest do
  use ExUnit.Case, async: true

  alias Synctera.Pagination

  test "streams items across multiple pages, following next_page_token" do
    pages = %{
      nil => {[1, 2], "tok1"},
      "tok1" => {[3, 4], "tok2"},
      "tok2" => {[5], nil}
    }

    fetch_page = fn token ->
      {items, next} = Map.fetch!(pages, token)
      {:ok, items, next}
    end

    assert Pagination.stream(fetch_page) |> Enum.to_list() == [1, 2, 3, 4, 5]
  end

  test "collect_all/1 drains the stream into a list" do
    fetch_page = fn
      nil -> {:ok, [1, 2, 3], nil}
    end

    assert Pagination.collect_all(fetch_page) == [1, 2, 3]
  end

  test "handles an empty first page gracefully" do
    fetch_page = fn nil -> {:ok, [], nil} end
    assert Pagination.collect_all(fetch_page) == []
  end

  test "is lazy — does not fetch pages beyond what's consumed" do
    {:ok, agent} = Agent.start_link(fn -> 0 end)

    fetch_page = fn token ->
      Agent.update(agent, &(&1 + 1))

      case token do
        nil -> {:ok, [1, 2], "tok1"}
        "tok1" -> {:ok, [3, 4], "tok2"}
        "tok2" -> {:ok, [5, 6], nil}
      end
    end

    result = Pagination.stream(fetch_page) |> Enum.take(1)
    assert result == [1]
    assert Agent.get(agent, & &1) == 1

    Agent.stop(agent)
  end

  test "raises Synctera.UsageError when the fetcher returns an error" do
    fetch_page = fn nil -> {:error, :boom} end

    assert_raise Synctera.UsageError, ~r/pagination fetch failed/, fn ->
      Pagination.collect_all(fetch_page)
    end
  end
end
