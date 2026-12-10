defmodule Ravasta.Webhooks do
  @moduledoc "Webhook endpoints. To check a delivery's signature see `Ravasta.Webhook`."

  alias Ravasta.HTTP
  alias Ravasta.Model.Webhook

  @doc """
  Register an endpoint. Options: `:description`, `:event_types` (a list).
  `signing_secret` on the result is shown once. Not retried after a 5xx or
  network error: the API cannot de-duplicate it.
  """
  @spec create(Ravasta.t(), String.t(), keyword()) ::
          {:ok, Webhook.t()} | {:error, Ravasta.Error.t()}
  def create(client, url, opts \\ []) do
    body =
      %{url: url}
      |> put_present(:description, opts[:description])
      |> put_present(:event_types, opts[:event_types])

    with {:ok, data, _} <- HTTP.request(client, :post, "/webhooks", body: body) do
      {:ok, Webhook.from_map(data["data"])}
    end
  end

  @doc "Like `create/3` but raises `Ravasta.Error`."
  def create!(client, url, opts \\ []), do: HTTP.unwrap!(create(client, url, opts))

  defp put_present(map, _key, nil), do: map
  defp put_present(map, _key, ""), do: map
  defp put_present(map, _key, []), do: map
  defp put_present(map, key, value), do: Map.put(map, key, value)
end
