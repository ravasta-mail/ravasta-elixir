defmodule Ravasta.Events do
  @moduledoc """
  Delivery events, newest first.

  Options for `list/2` and `stream/2`: `:email_id`, `:limit` (1 to 100,
  default 25) and `:cursor`.
  """

  alias Ravasta.HTTP
  alias Ravasta.Model.{Event, Page}

  @doc "One page of events."
  @spec list(Ravasta.t(), keyword()) :: {:ok, Page.t()} | {:error, Ravasta.Error.t()}
  def list(client, opts \\ []) do
    query = [email_id: opts[:email_id], limit: opts[:limit], cursor: opts[:cursor]]

    with {:ok, data, _} <- HTTP.request(client, :get, "/events", query: query, repeatable: true) do
      pagination = data["pagination"] || %{}

      {:ok,
       %Page{
         data: Enum.map(data["data"], &Event.from_map/1),
         has_more: pagination["has_more"] == true,
         next_cursor: pagination["next_cursor"]
       }}
    end
  end

  @doc "Like `list/2` but raises `Ravasta.Error`."
  def list!(client, opts \\ []), do: HTTP.unwrap!(list(client, opts))

  @doc """
  A lazy `Stream` of every event across pages. Pages are fetched on demand;
  an API error raises `Ravasta.Error` while the stream is consumed.
  """
  @spec stream(Ravasta.t(), keyword()) :: Enumerable.t()
  def stream(client, opts \\ []) do
    Stream.resource(
      fn -> {:next, opts[:cursor]} end,
      fn
        :done ->
          {:halt, :done}

        {:next, cursor} ->
          page = list!(client, Keyword.put(opts, :cursor, cursor))

          if page.has_more and page.next_cursor do
            {page.data, {:next, page.next_cursor}}
          else
            {page.data, :done}
          end
      end,
      fn _ -> :ok end
    )
  end
end
