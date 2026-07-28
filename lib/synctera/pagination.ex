defmodule Synctera.Pagination do
  @moduledoc """
  Cursor-pagination helpers built on `Stream.resource/3` for lazy,
  idiomatic-Elixir iteration over Synctera list endpoints, which return
  `next_page_token` and accept it back as `page_token`.
  """

  @doc """
  Builds a lazy `Stream` of individual items across all pages of a paginated
  Synctera list endpoint.

  `fetch_page` is called with `nil` for the first page, then with each
  successive `next_page_token` until one returns `nil`. It must return
  `{:ok, items, next_page_token}` or `{:error, reason}`.

  ## Example

      Synctera.Pagination.stream(fn page_token ->
        with {:ok, page} <- Synctera.Persons.list_persons(client, page_token: page_token) do
          {:ok, page["persons"], page["next_page_token"]}
        end
      end)
      |> Stream.each(&IO.inspect/1)
      |> Stream.run()
  """
  @spec stream((String.t() | nil -> {:ok, [term()], String.t() | nil} | {:error, term()})) ::
          Enumerable.t()
  def stream(fetch_page) when is_function(fetch_page, 1) do
    Stream.resource(
      fn -> {:first, nil} end,
      fn
        :done ->
          {:halt, :done}

        {:first, _token} = state ->
          fetch_next(fetch_page, nil, state)

        {:next, token} = state ->
          fetch_next(fetch_page, token, state)
      end,
      fn _ -> :ok end
    )
  end

  defp fetch_next(fetch_page, token, _state) do
    case fetch_page.(token) do
      {:ok, items, nil} ->
        {items, :done}

      {:ok, items, next_token} ->
        {items, {:next, next_token}}

      {:error, reason} ->
        raise Synctera.UsageError, message: "pagination fetch failed: #{inspect(reason)}"
    end
  end

  @doc "Collects an entire paginated resource into a single list. Use with care on large collections."
  @spec collect_all((String.t() | nil -> {:ok, [term()], String.t() | nil} | {:error, term()})) ::
          [term()]
  def collect_all(fetch_page) do
    fetch_page |> stream() |> Enum.to_list()
  end
end
