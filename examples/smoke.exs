# Send one email. Needs RAVASTA_API_KEY; RAVASTA_BASE_URL, RAVASTA_FROM and
# RAVASTA_TO are optional. Run with: mix run examples/smoke.exs
client = Ravasta.from_env()

case Ravasta.Emails.send(client, %{
       from: System.get_env("RAVASTA_FROM", "orders@shop.test"),
       to: System.get_env("RAVASTA_TO", "ann@example.org"),
       subject: "Ravasta Elixir SDK smoke test",
       text: "It works."
     }) do
  {:ok, receipt} ->
    IO.puts("queued #{receipt.id}")

  {:error, error} ->
    IO.puts(:stderr, "send failed: #{Exception.message(error)}")
    System.halt(1)
end
