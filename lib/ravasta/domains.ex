defmodule Ravasta.Domains do
  @moduledoc "Sending domains and the DNS records they need."

  alias Ravasta.HTTP
  alias Ravasta.Model.{DnsRecord, Domain}

  @doc "Register a domain. Not retried after a 5xx or network error: the API cannot de-duplicate it."
  @spec create(Ravasta.t(), String.t()) :: {:ok, Domain.t()} | {:error, Ravasta.Error.t()}
  def create(client, name) do
    with {:ok, data, _} <- HTTP.request(client, :post, "/domains", body: %{name: name}) do
      {:ok, Domain.from_map(data["data"])}
    end
  end

  @doc "Like `create/2` but raises `Ravasta.Error`."
  def create!(client, name), do: HTTP.unwrap!(create(client, name))

  @doc "Fetch one domain."
  @spec get(Ravasta.t(), String.t()) :: {:ok, Domain.t()} | {:error, Ravasta.Error.t()}
  def get(client, domain_id) do
    with {:ok, data, _} <-
           HTTP.request(client, :get, "/domains/" <> HTTP.path_id(domain_id), repeatable: true) do
      {:ok, Domain.from_map(data["data"])}
    end
  end

  @doc "Like `get/2` but raises `Ravasta.Error`."
  def get!(client, domain_id), do: HTTP.unwrap!(get(client, domain_id))

  @doc "The DNS records to publish for a domain."
  @spec dns(Ravasta.t(), String.t()) :: {:ok, [DnsRecord.t()]} | {:error, Ravasta.Error.t()}
  def dns(client, domain_id) do
    path = "/domains/" <> HTTP.path_id(domain_id) <> "/dns"

    with {:ok, data, _} <- HTTP.request(client, :get, path, repeatable: true) do
      {:ok, Enum.map(data["data"], &DnsRecord.from_map/1)}
    end
  end

  @doc "Like `dns/2` but raises `Ravasta.Error`."
  def dns!(client, domain_id), do: HTTP.unwrap!(dns(client, domain_id))
end
