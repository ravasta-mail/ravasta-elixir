defmodule Ravasta.Usage do
  @moduledoc "Usage of the current billing period."

  alias Ravasta.HTTP

  @doc "Fetch usage, including `credit_balance`."
  @spec get(Ravasta.t()) :: {:ok, Ravasta.Model.Usage.t()} | {:error, Ravasta.Error.t()}
  def get(client) do
    with {:ok, data, _} <- HTTP.request(client, :get, "/usage", repeatable: true) do
      {:ok, Ravasta.Model.Usage.from_map(data["data"])}
    end
  end

  @doc "Like `get/1` but raises `Ravasta.Error`."
  def get!(client), do: HTTP.unwrap!(get(client))
end
