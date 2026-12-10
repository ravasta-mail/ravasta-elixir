defmodule Ravasta.WebhookTest do
  use ExUnit.Case, async: true

  alias Ravasta.Webhook

  # Vector computed with the algorithm of services/core/internal/webhooks.Sign.
  @secret "whsec_testsecret0123456789"
  @body ~s({"id":"evt_1","type":"email.delivered"})
  @sig "v1=e75940b1ca99f98bdf45ae27fa0662cbc4d2baa8f2ba081779190809f71ac549"
  @ts 1_700_000_000

  test "known vector" do
    assert Webhook.sign(@secret, @ts, @body) == @sig
  end

  test "accepts" do
    ts = Integer.to_string(@ts)
    assert Webhook.verify(@secret, ts, @sig, @body, now: @ts + 60) == :ok
    assert Webhook.verify(@secret, ts, @sig, @body, now: @ts) == :ok
    assert Webhook.verify(@secret, ts, "v1=00 " <> @sig, @body, now: @ts) == :ok
    assert Webhook.verify(@secret, ts, @sig <> " v1=00", @body, now: @ts) == :ok
    assert Webhook.verify(@secret, ts, @sig, @body, now: @ts + 300) == :ok
    assert Webhook.verify!(@secret, ts, @sig, @body, now: @ts) == :ok
  end

  test "rejects" do
    cases = [
      {"wrong secret", [secret: "whsec_other"], :signature_mismatch},
      {"tampered body", [body: @body <> " "], :signature_mismatch},
      {"timestamp swapped", [ts: Integer.to_string(@ts + 1)], :signature_mismatch},
      {"garbage timestamp", [ts: "soon"], :invalid_timestamp},
      {"empty signature", [sig: ""], :signature_mismatch},
      {"short signature", [sig: "v1=ab"], :signature_mismatch},
      {"too old", [now: @ts + 301], :stale_timestamp},
      {"too far in the future", [now: @ts - 301], :stale_timestamp}
    ]

    for {name, over, reason} <- cases do
      a =
        Keyword.merge(
          [secret: @secret, ts: Integer.to_string(@ts), sig: @sig, body: @body, now: @ts],
          over
        )

      assert Webhook.verify(a[:secret], a[:ts], a[:sig], a[:body], now: a[:now]) ==
               {:error, reason},
             name
    end

    assert_raise Ravasta.WebhookVerificationError, ~r/stale_timestamp/, fn ->
      Webhook.verify!(@secret, "1700000000", @sig, @body, now: @ts + 1000)
    end
  end

  test "signature mismatch is reported before staleness" do
    assert Webhook.verify(@secret, "1700000000", "v1=00", @body, now: @ts + 1000) ==
             {:error, :signature_mismatch}
  end
end
