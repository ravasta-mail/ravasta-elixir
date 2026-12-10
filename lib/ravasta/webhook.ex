defmodule Ravasta.WebhookVerificationError do
  @moduledoc "Raised by `Ravasta.Webhook.verify!/5`. `reason` says why."
  defexception [:reason, :message]

  @impl true
  def exception(reason) when is_atom(reason) do
    %__MODULE__{reason: reason, message: "webhook verification failed: #{reason}"}
  end
end

defmodule Ravasta.Webhook do
  @moduledoc """
  Webhook signature verification (no HTTP).

  Mirrors the API's signer: the MAC is HMAC-SHA256 over `"<unix seconds>.<raw body>"`,
  keyed with the whole secret string (the `whsec_` prefix included), sent as
  `Webhook-Signature: v1=<hex>`. Always pass the raw request body, not
  re-encoded JSON.
  """

  @header_id "Webhook-Id"
  @header_timestamp "Webhook-Timestamp"
  @header_signature "Webhook-Signature"
  @tolerance 300

  def header_id, do: @header_id
  def header_timestamp, do: @header_timestamp
  def header_signature, do: @header_signature

  @doc "The `v1=<hex>` signature for a timestamp (Unix seconds) and raw body."
  @spec sign(String.t(), integer(), binary()) :: String.t()
  def sign(secret, timestamp, body) when is_integer(timestamp) and is_binary(body) do
    mac = :crypto.mac(:hmac, :sha256, secret, [Integer.to_string(timestamp), ".", body])
    "v1=" <> Base.encode16(mac, case: :lower)
  end

  @doc """
  Verify a delivery. `signature_header` may list several space-separated
  signatures (secret rotation); one match is enough.

  Options: `:tolerance` in seconds (default 300, either direction) and `:now`
  (Unix seconds, for tests).

  Returns `:ok` or `{:error, reason}` with reason `:invalid_timestamp`,
  `:signature_mismatch` or `:stale_timestamp`. The signature is checked
  before the timestamp's age.
  """
  @spec verify(String.t(), String.t(), String.t(), binary(), keyword()) ::
          :ok | {:error, :invalid_timestamp | :signature_mismatch | :stale_timestamp}
  def verify(secret, timestamp_header, signature_header, body, opts \\ []) do
    case parse_timestamp(timestamp_header) do
      :error ->
        {:error, :invalid_timestamp}

      {:ok, ts} ->
        expected = sign(secret, ts, body)

        # Every candidate is compared; there is no early exit.
        matched =
          (signature_header || "")
          |> String.split()
          |> Enum.map(&secure_equal?(&1, expected))
          |> Enum.reduce(false, &(&1 or &2))

        now = Keyword.get(opts, :now) || System.os_time(:second)
        tolerance = Keyword.get(opts, :tolerance, @tolerance)

        cond do
          not matched -> {:error, :signature_mismatch}
          abs(now - ts) > tolerance -> {:error, :stale_timestamp}
          true -> :ok
        end
    end
  end

  @doc "Like `verify/5` but raises `Ravasta.WebhookVerificationError`."
  def verify!(secret, timestamp_header, signature_header, body, opts \\ []) do
    case verify(secret, timestamp_header, signature_header, body, opts) do
      :ok -> :ok
      {:error, reason} -> raise Ravasta.WebhookVerificationError, reason
    end
  end

  defp parse_timestamp(value) when is_binary(value) do
    case Integer.parse(String.trim(value)) do
      {ts, ""} -> {:ok, ts}
      _ -> :error
    end
  end

  defp parse_timestamp(_), do: :error

  # Constant-time comparison of equal-length binaries (lengths are public).
  defp secure_equal?(a, b) when byte_size(a) == byte_size(b) do
    import Bitwise

    diff =
      Enum.reduce(Enum.zip(:binary.bin_to_list(a), :binary.bin_to_list(b)), 0, fn {x, y}, acc ->
        bor(acc, bxor(x, y))
      end)

    diff == 0
  end

  defp secure_equal?(_, _), do: false
end
