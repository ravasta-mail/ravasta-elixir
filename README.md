# ravasta (Elixir)

Elixir client for the Ravasta developer API (`/v1`, API-key authenticated).
One runtime dependency (`jason`); HTTP goes through Erlang's built-in `:httpc`
with TLS peer and hostname verification. Needs Elixir 1.14+ and OTP 25+
(for the system CA store).

```elixir
{:ravasta, "~> 0.1.0"}
```

## Quick start

```elixir
client = Ravasta.new(System.fetch_env!("RAVASTA_API_KEY"))
# options: base_url:, timeout: (ms, default 30_000), max_retries: (default 2),
#          transport:, sleep:

{:ok, receipt} =
  Ravasta.Emails.send(
    client,
    %{from: "Shop <orders@shop.example>", to: ["ann@example.org"], subject: "Your order", text: "Thanks!"},
    idempotency_key: "order-42"
  )
```

The base URL is the host only (`http://localhost:8090`); the client adds `/v1`.
Every function returns `{:ok, result}` or `{:error, %Ravasta.Error{}}`; each has
a bang variant (`send!`) that returns the result or raises. Timestamps are
`DateTime`. A template send takes `template_id` and `template_data` and no
`subject`, `html` or `text`. Attachments: `Ravasta.Emails.attachment("a.pdf", bytes)`.

## Surface

| Call | Endpoint |
| --- | --- |
| `Ravasta.Emails.send/3`, `send_batch/3`, `get/2` | `POST /v1/emails`, `POST /v1/emails/batch`, `GET /v1/emails/{id}` |
| `Ravasta.Events.list/2`, `stream/2` | `GET /v1/events` |
| `Ravasta.Usage.get/1` | `GET /v1/usage` (includes `credit_balance`) |
| `Ravasta.Domains.create/2`, `get/2`, `dns/2` | `POST /v1/domains`, `GET /v1/domains/{id}`, `.../dns` |
| `Ravasta.Webhooks.create/3` | `POST /v1/webhooks` |
| `Ravasta.Webhook.verify/5`, `sign/3` | signature helpers |

The API has no domain list or webhook list on `/v1`, so the SDK has none.

## Idempotency and retries

Sends always carry an `Idempotency-Key` (yours, or a random `ravasta-elixir-...`
one), reused on every retry. Requests are repeated up to `max_retries` (default
2) times with exponential backoff and full jitter on: 429 (waiting
`Retry-After`; above 60 s the error is returned at once), and 5xx and network
errors for GETs and sends. `Domains.create` and `Webhooks.create` are not
repeated after a 5xx or network error; a 429 always is. Redirects are not
followed.

## Errors

```elixir
case Ravasta.Emails.send(client, params) do
  {:ok, receipt} -> receipt.id
  {:error, %Ravasta.Error{type: :validation, details: details}} -> Enum.map(details, & &1.field)
  {:error, %Ravasta.Error{type: :rate_limit, retry_after: s}} -> s
  {:error, %Ravasta.Error{type: :connection}} -> :retry_later
end
```

`type` is `:bad_request`, `:authentication`, `:permission_denied`, `:not_found`,
`:conflict`, `:validation`, `:rate_limit`, `:server`, `:api` or `:connection`.
Fields: `status`, `code`, `message`, `request_id`, `details`, `resource_id`,
`retry_after`. The API key never appears in errors or in `inspect(client)`.

## Pagination

```elixir
client |> Ravasta.Events.stream(email_id: id) |> Enum.each(&IO.inspect(&1.type))
```

`Events.list/2` returns one page (`data`, `has_more`, `next_cursor`). `stream/2`
is a lazy `Stream` that fetches pages on demand and raises `Ravasta.Error` on an
API error.

## Verifying webhooks

Use the raw request body, not re-encoded JSON:

```elixir
Ravasta.Webhook.verify(secret, timestamp_header, signature_header, raw_body)
# :ok | {:error, :invalid_timestamp | :signature_mismatch | :stale_timestamp}
```

## Tests

Tests run against a local mock server written with `:gen_tcp`. In Docker:

```
docker run --rm -e MIX_ENV=test -v "$PWD:/work" -v ravasta-sdk-elixir-cache:/root/.mix \
  -v ravasta-sdk-elixir-hex:/root/.hex -w /work elixir:1.17 \
  sh -c "mix local.hex --force && mix local.rebar --force && mix deps.get && mix test"
```

Live smoke: set `RAVASTA_API_KEY` (and `RAVASTA_BASE_URL`), then
`mix run examples/smoke.exs`.
