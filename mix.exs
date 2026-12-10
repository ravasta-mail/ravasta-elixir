defmodule Ravasta.MixProject do
  use Mix.Project

  @version "0.1.0"
  @source_url "https://github.com/ravasta-mail/ravasta-elixir"

  def project do
    [
      app: :ravasta,
      version: @version,
      elixir: "~> 1.14",
      elixirc_paths: elixirc_paths(Mix.env()),
      start_permanent: Mix.env() == :prod,
      deps: deps(),
      description: "Elixir client for the Ravasta email API.",
      package: package(),
      source_url: @source_url
    ]
  end

  def application do
    [extra_applications: [:crypto, :inets, :ssl, :public_key]]
  end

  defp elixirc_paths(:test), do: ["lib", "test/support"]
  defp elixirc_paths(_), do: ["lib"]

  defp deps do
    [{:jason, "~> 1.4"}]
  end

  defp package do
    [
      licenses: ["MIT"],
      links: %{"GitHub" => @source_url, "Website" => "https://ravasta.com", "Docs" => "https://docs.ravasta.com/sdks"},
      files: ~w(lib mix.exs README.md LICENSE .formatter.exs)
    ]
  end
end
