defmodule Ravasta do
  @moduledoc """
  Client for the Ravasta developer API (`/v1`, API-key authenticated).

      client = Ravasta.new(System.fetch_env!("RAVASTA_API_KEY"))

      {:ok, receipt} =
        Ravasta.Emails.send(client, %{
          from: "Shop <orders@shop.example>",
          to: "ann@example.org",
          subject: "Your order",
          text: "Thanks!"
        })

  Options of `new/2`:

    * `:base_url` - the host only, default `"https://api.ravasta.com"`
      (`"http://localhost:8090"` locally). The client appends `/v1`.
    * `:timeout` - per-attempt timeout in milliseconds, default `30_000`.
    * `:max_retries` - repeats after the first attempt, default `2`.
    * `:transport` - a function replacing the HTTP layer. It receives
      `(method, url, headers, body, timeout_ms)` and returns
      `{:ok, status, headers, body}` (headers a map with lower-case string keys)
      or `{:error, reason}`.
    * `:sleep` - a function taking seconds (a float) used to wait between
      attempts; swap it in tests.

  The API key is held inside a closure, so it is never shown by `inspect/1`,
  never part of an error, and never logged.
  """

  @version "0.1.0"

  @enforce_keys [:key_fun, :base_url, :timeout, :max_retries, :transport, :sleep]
  defstruct [:key_fun, :base_url, :timeout, :max_retries, :transport, :sleep]

  @type t :: %__MODULE__{}

  @doc "The library version."
  @spec version() :: String.t()
  def version, do: @version

  @doc "Build a client from an API key."
  @spec new(String.t(), keyword()) :: t()
  def new(api_key, opts \\ []) when is_binary(api_key) and is_list(opts) do
    base = Keyword.get(opts, :base_url, "https://api.ravasta.com")

    %__MODULE__{
      key_fun: fn -> api_key end,
      base_url: String.trim_trailing(base, "/"),
      timeout: Keyword.get(opts, :timeout, 30_000),
      max_retries: Keyword.get(opts, :max_retries, 2),
      transport: Keyword.get(opts, :transport, &Ravasta.HTTP.httpc/5),
      sleep: Keyword.get(opts, :sleep, &Ravasta.HTTP.sleep/1)
    }
  end

  @doc """
  Build a client from `RAVASTA_API_KEY` (required) and `RAVASTA_BASE_URL`
  (optional). Raises when the key is not set.
  """
  @spec from_env(keyword()) :: t()
  def from_env(opts \\ []) do
    key = System.get_env("RAVASTA_API_KEY") || raise ArgumentError, "RAVASTA_API_KEY is not set"

    opts =
      case System.get_env("RAVASTA_BASE_URL") do
        nil -> opts
        "" -> opts
        url -> Keyword.put_new(opts, :base_url, url)
      end

    new(key, opts)
  end
end

defimpl Inspect, for: Ravasta do
  import Inspect.Algebra

  def inspect(client, _opts) do
    concat([
      "#Ravasta<base_url: ",
      to_doc(client.base_url, %Inspect.Opts{}),
      ", api_key: \"[REDACTED]\">"
    ])
  end
end
