defmodule Ravasta.MockCase do
  @moduledoc false
  use ExUnit.CaseTemplate

  alias Ravasta.MockServer

  using do
    quote do
      import Ravasta.MockServer,
        only: [ok: 1, ok: 2, ok: 3, ok: 4, err: 2, err: 3, raw: 2, raw: 3, drop: 0]

      import Ravasta.MockCase
      alias Ravasta.MockServer
    end
  end

  @key "ravasta_live_secretkey"

  def key, do: @key

  @doc "A server for the steps, and a client whose sleeps are sent to the test process, not waited."
  def serve(steps, opts \\ []) do
    srv = MockServer.start(List.wrap(steps))
    parent = self()

    client =
      Ravasta.new(
        @key,
        Keyword.merge([base_url: srv.url, sleep: fn s -> send(parent, {:slept, s}) end], opts)
      )

    {srv, client}
  end

  def slept(acc \\ []) do
    receive do
      {:slept, s} -> slept(acc ++ [s])
    after
      0 -> acc
    end
  end
end
