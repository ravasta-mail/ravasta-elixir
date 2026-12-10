defmodule Ravasta.ResourcesTest do
  use Ravasta.MockCase, async: true

  @ev %{
    email_id: "e1",
    type: "delivered",
    stream: "transactional",
    test_mode: false,
    occurred_at: "2026-01-01T00:00:00Z"
  }

  defp events(ids), do: Enum.map(ids, &Map.put(@ev, :id, &1))

  test "list returns one page and builds the query" do
    {srv, c} = serve(ok(events(["a", "b"]), 200, [], %{has_more: true, next_cursor: "c2"}))
    {:ok, pg} = Ravasta.Events.list(c, email_id: "e1", limit: 2)
    assert {length(pg.data), pg.has_more, pg.next_cursor} == {2, true, "c2"}
    assert [%Ravasta.Model.Event{occurred_at: %DateTime{year: 2026}} | _] = pg.data
    assert [%{path: "/v1/events?email_id=e1&limit=2"}] = MockServer.requests(srv)
  end

  test "stream follows cursors lazily" do
    {srv, c} =
      serve([
        ok(events(["a", "b"]), 200, [], %{has_more: true, next_cursor: "c2"}),
        ok(events(["c"]), 200, [], %{has_more: false})
      ])

    stream = Ravasta.Events.stream(c, limit: 2)
    assert MockServer.requests(srv) == []
    assert Enum.map(stream, & &1.id) == ["a", "b", "c"]
    [first, second] = MockServer.requests(srv)
    refute first.path =~ "cursor"
    assert second.path =~ "cursor=c2"
  end

  test "stream stops fetching when the consumer stops" do
    {srv, c} = serve(ok(events(["a", "b"]), 200, [], %{has_more: true, next_cursor: "c2"}))
    assert [%{id: "a"}] = c |> Ravasta.Events.stream() |> Enum.take(1)
    assert length(MockServer.requests(srv)) == 1
  end

  test "stream raises an API error" do
    {_, c} = serve(err(403, "insufficient_scope"))

    e = assert_raise Ravasta.Error, fn -> c |> Ravasta.Events.stream() |> Enum.to_list() end
    assert e.type == :permission_denied
  end

  test "usage with credit balance" do
    {_, c} =
      serve(
        ok(%{
          period_start: "2026-01-01T00:00:00Z",
          period_end: "2026-02-01T00:00:00Z",
          emails_submitted: 10,
          emails_sent: 9,
          monthly_quota: 1000,
          remaining: 990,
          credit_balance: 40
        })
      )

    assert {:ok, u} = Ravasta.Usage.get(c)
    assert {u.remaining, u.credit_balance} == {990, 40}
  end

  test "domain create, get and dns" do
    dom = %{
      id: "d1",
      name: "a.test",
      status: "pending",
      sending_enabled: false,
      created_at: "2026-01-01T00:00:00Z",
      dns_records: [
        %{
          purpose: "spf",
          type: "TXT",
          name: "a.test",
          value: "v=spf1",
          status: "pending",
          last_checked_at: nil
        }
      ]
    }

    {srv, c} = serve(ok(dom, 201))
    {:ok, d} = Ravasta.Domains.create(c, "a.test")
    assert d.name == "a.test"
    assert [%Ravasta.Model.DnsRecord{purpose: "spf"}] = d.dns_records
    assert d.verified_at == nil
    [req] = MockServer.requests(srv)
    assert {req.path, req.body} == {"/v1/domains", ~s({"name":"a.test"})}

    rec = %{
      purpose: "spf",
      type: "TXT",
      name: "a.test",
      value: "v=spf1",
      status: "pending",
      last_checked_at: nil,
      problem_code: "not_found"
    }

    {srv, c} = serve(ok([rec]))
    {:ok, [r]} = Ravasta.Domains.dns(c, "d 1")
    assert {r.problem_code, r.last_checked_at} == {"not_found", nil}
    assert [%{path: "/v1/domains/d%201/dns"}] = MockServer.requests(srv)
  end

  test "webhook create" do
    {srv, c} =
      serve(
        ok(
          %{
            id: "w1",
            url: "https://h.test/x",
            description: "",
            event_types: [],
            enabled: true,
            created_at: "2026-01-01T00:00:00Z",
            signing_secret: "whsec_x"
          },
          201
        )
      )

    {:ok, w} = Ravasta.Webhooks.create(c, "https://h.test/x")
    assert w.signing_secret == "whsec_x"

    assert [%{body: ~s({"url":"https://h.test/x"}), path: "/v1/webhooks"}] =
             MockServer.requests(srv)

    {srv, c} = serve(ok(%{id: "w2", created_at: "2026-01-01T00:00:00Z"}, 201))

    Ravasta.Webhooks.create!(c, "https://h.test/y",
      description: "d",
      event_types: ["email.delivered"]
    )

    [%{body: body}] = MockServer.requests(srv)

    assert Jason.decode!(body) == %{
             "url" => "https://h.test/y",
             "description" => "d",
             "event_types" => ["email.delivered"]
           }
  end
end
