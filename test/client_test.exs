defmodule Ravasta.ClientTest do
  use Ravasta.MockCase, async: true

  @receipt %{id: "e1", status: "queued", stream: "transactional", test_mode: false}
  @msg %{from: "a@x.test", to: "b@y.test", subject: "Hi", text: "yo"}

  describe "send" do
    test "headers, body and replay flag" do
      {srv, c} = serve(ok(@receipt, 202, [{"Idempotent-Replayed", "true"}]))
      assert {:ok, r} = Ravasta.Emails.send(c, @msg)
      assert {r.id, r.replayed} == {"e1", true}
      [req] = MockServer.requests(srv)
      assert req.method == "POST"
      assert req.path == "/v1/emails"
      assert req.headers["authorization"] == "Bearer " <> key()
      assert req.headers["user-agent"] == "ravasta-elixir/" <> Ravasta.version()
      assert req.headers["accept"] == "application/json"
      assert req.headers["content-type"] == "application/json"
      body = Jason.decode!(req.body)
      assert body["from"] == "a@x.test"
      refute Map.has_key?(body, "cc")
    end

    test "nil params are dropped and keyword lists work" do
      {srv, c} = serve(ok(@receipt, 202))
      {:ok, r} = Ravasta.Emails.send(c, from: "a@x.test", to: ["b@y.test"], subject: "s", cc: nil)
      assert r.replayed == false
      [req] = MockServer.requests(srv)

      assert Jason.decode!(req.body) == %{
               "from" => "a@x.test",
               "to" => ["b@y.test"],
               "subject" => "s"
             }
    end

    test "idempotency key given and generated" do
      {srv, c} = serve(ok(@receipt, 202))
      Ravasta.Emails.send!(c, @msg, idempotency_key: "order-42")
      Ravasta.Emails.send!(c, @msg)
      [a, b] = MockServer.requests(srv)
      assert a.headers["idempotency-key"] == "order-42"
      assert String.starts_with?(b.headers["idempotency-key"], "ravasta-elixir-")
    end

    test "batch and get" do
      {srv, c} = serve(ok([@receipt, @receipt], 202))
      assert {:ok, [_, _]} = Ravasta.Emails.send_batch(c, [@msg, @msg])
      [req] = MockServer.requests(srv)
      assert req.path == "/v1/emails/batch"
      assert length(Jason.decode!(req.body)["emails"]) == 2
      assert String.starts_with?(req.headers["idempotency-key"], "ravasta-elixir-")

      {_, c} =
        serve(
          ok(%{
            id: "e1",
            status: "delivered",
            stream: "transactional",
            from: "a@x.test",
            subject: "s",
            to: "b@y.test",
            recipient_count: 1,
            test_mode: false,
            submitted_at: "2026-01-02T03:04:05Z",
            recipients: [
              %{
                email: "b@y.test",
                type: "to",
                status: "delivered",
                delivered_at: "2026-01-02T03:04:09Z"
              }
            ]
          })
        )

      {:ok, m} = Ravasta.Emails.get(c, "e1")
      [rcpt] = m.recipients
      assert m.from == "a@x.test"
      assert %DateTime{second: 5} = m.submitted_at
      assert %DateTime{second: 9} = rcpt.delivered_at
      assert rcpt.failed_at == nil
    end

    test "template send carries no subject, html or text" do
      {srv, c} = serve(ok(%{@receipt | stream: "marketing"}, 202))
      data = %{first_name: "Asha", fields: %{seats: 3}}

      Ravasta.Emails.send!(c, %{
        from: "a@x.test",
        to: "b@y.test",
        template_id: "t1",
        template_data: data
      })

      [req] = MockServer.requests(srv)

      assert Jason.decode!(req.body) == %{
               "from" => "a@x.test",
               "to" => "b@y.test",
               "template_id" => "t1",
               "template_data" => %{"first_name" => "Asha", "fields" => %{"seats" => 3}}
             }
    end

    test "attachment helper base64-encodes" do
      a = Ravasta.Emails.attachment("a.txt", "hello", content_type: "text/plain")
      assert a == %{filename: "a.txt", content: "aGVsbG8=", content_type: "text/plain"}
    end
  end

  describe "errors" do
    test "each error class" do
      cases = [
        {400, "invalid_json", :bad_request},
        {401, "invalid_api_key", :authentication},
        {403, "insufficient_scope", :permission_denied},
        {404, "not_found", :not_found},
        {409, "domain_exists", :conflict},
        {422, "validation_failed", :validation},
        {429, "rate_limited", :rate_limit},
        {500, "internal_error", :server},
        {418, "teapot", :api}
      ]

      for {status, code, type} <- cases do
        {_, c} = serve(err(status, code), max_retries: 0)
        assert {:error, %Ravasta.Error{} = e} = Ravasta.Usage.get(c)
        assert {e.type, e.status, e.code, e.request_id} == {type, status, code, "req_1"}
        assert Exception.message(e) =~ code
      end
    end

    test "bang variant raises" do
      {_, c} = serve(err(404, "not_found"))
      e = assert_raise Ravasta.Error, fn -> Ravasta.Domains.get!(c, "d1") end
      assert e.type == :not_found
    end

    test "details, resource_id and non-envelope bodies" do
      {_, c} =
        serve(
          err(422, "validation_failed", details: [%{field: "emails[3].to", message: "required"}])
        )

      {:error, e} = Ravasta.Emails.send(c, @msg)
      assert [%Ravasta.FieldError{field: "emails[3].to", message: "required"}] = e.details

      {_, c} = serve(raw(400, "<html>nope</html>", [{"X-Request-Id", "gw-9"}]))
      {:error, e} = Ravasta.Usage.get(c)

      assert {e.type, e.code, e.request_id, e.status} ==
               {:bad_request, "unexpected_response", "gw-9", 400}

      {_, c} = serve(raw(502, "<html>bad gateway</html>"), max_retries: 0)
      {:error, e} = Ravasta.Usage.get(c)
      assert {e.type, e.code} == {:server, "unexpected_response"}
    end

    test "connection error and the key never leaking" do
      {srv, c} = serve(drop(), max_retries: 1)
      assert {:error, %Ravasta.Error{type: :connection, status: nil} = e} = Ravasta.Usage.get(c)
      assert length(MockServer.requests(srv)) == 2
      refute Exception.message(e) <> inspect(e) <> inspect(c) =~ "secretkey"
    end

    test "redirects are not followed" do
      {srv, c} = serve(raw(302, "", [{"Location", "http://127.0.0.1:1/x"}]), max_retries: 0)
      assert {:error, %Ravasta.Error{type: :api, status: 302}} = Ravasta.Usage.get(c)
      assert length(MockServer.requests(srv)) == 1
    end
  end

  describe "retries" do
    @usage %{
      emails_sent: 5,
      remaining: 1,
      period_start: "2026-01-01T00:00:00Z",
      period_end: "2026-02-01T00:00:00Z",
      emails_submitted: 5,
      monthly_quota: 9
    }

    test "429 honours Retry-After" do
      {_, c} = serve([err(429, "rate_limited", headers: [{"Retry-After", "3"}]), ok(@usage)])
      assert {:ok, u} = Ravasta.Usage.get(c)
      assert u.emails_sent == 5
      assert u.credit_balance == 0
      assert slept() == [3.0]
    end

    test "429 longer than the cap is raised at once" do
      {srv, c} = serve(err(429, "rate_limited", headers: [{"Retry-After", "600"}]))

      assert {:error, %Ravasta.Error{type: :rate_limit, retry_after: 600.0}} =
               Ravasta.Usage.get(c)

      assert slept() == []
      assert length(MockServer.requests(srv)) == 1
    end

    test "5xx retry of a keyed send reuses the key" do
      {srv, c} = serve([err(503, "unavailable"), ok(@receipt, 202)])
      assert {:ok, _} = Ravasta.Emails.send(c, @msg)
      keys = for r <- MockServer.requests(srv), do: r.headers["idempotency-key"]
      assert [k, k] = keys
      assert [s] = slept()
      assert s >= 0 and s <= 0.5
    end

    test "GET retried on a network error and a 5xx" do
      dom = %{
        id: "d1",
        name: "a",
        status: "pending",
        sending_enabled: false,
        created_at: "2026-01-01T00:00:00Z"
      }

      {srv, c} = serve([drop(), err(500, "internal_error"), ok(dom)])
      assert {:ok, %{id: "d1"}} = Ravasta.Domains.get(c, "d1")
      assert length(MockServer.requests(srv)) == 3
    end

    test "unkeyed writes are not repeated after a 5xx or network error, but a 429 is" do
      {srv, c} = serve([err(500, "internal_error"), ok(%{}, 201)])
      assert {:error, %Ravasta.Error{type: :server}} = Ravasta.Domains.create(c, "a.test")
      assert length(MockServer.requests(srv)) == 1

      {srv, c} = serve([drop(), ok(%{}, 201)])

      assert {:error, %Ravasta.Error{type: :connection}} =
               Ravasta.Webhooks.create(c, "https://h.test/x")

      assert length(MockServer.requests(srv)) == 1

      dom = %{
        id: "d1",
        name: "a.test",
        status: "pending",
        sending_enabled: false,
        created_at: "2026-01-01T00:00:00Z"
      }

      {srv, c} = serve([err(429, "rate_limited"), ok(dom, 201)])
      assert {:ok, %{id: "d1"}} = Ravasta.Domains.create(c, "a.test")
      assert length(MockServer.requests(srv)) == 2
    end

    test "gives up after max retries" do
      {srv, c} = serve(err(503, "unavailable"))
      assert {:error, %Ravasta.Error{type: :server}} = Ravasta.Usage.get(c)
      assert length(MockServer.requests(srv)) == 3
      assert length(slept()) == 2
    end

    test "backoff stays within the jitter bounds" do
      for attempt <- 0..6 do
        s = Ravasta.HTTP.backoff(attempt)
        assert s >= 0 and s <= min(8.0, 0.5 * :math.pow(2, attempt))
      end
    end
  end

  describe "client" do
    test "inspect never shows the key" do
      c = Ravasta.new(key())
      refute inspect(c) =~ "secretkey"
      refute inspect(c, structs: false) =~ "secretkey"
      assert inspect(c) =~ "https://api.ravasta.com"
      refute "#{inspect(c, limit: :infinity, printable_limit: :infinity)}" =~ key()
    end

    test "base url trailing slash is trimmed and a custom transport is used" do
      parent = self()

      transport = fn method, url, headers, body, timeout ->
        send(parent, {:called, method, url, headers, body, timeout})

        {:ok, 200, %{},
         ~s({"data":{"period_start":"2026-01-01T00:00:00Z","period_end":"2026-02-01T00:00:00Z"}})}
      end

      c = Ravasta.new(key(), base_url: "http://h.test/", transport: transport, timeout: 1234)
      assert {:ok, %{credit_balance: 0}} = Ravasta.Usage.get(c)
      assert_received {:called, :get, "http://h.test/v1/usage", _, nil, 1234}
    end
  end
end
