defmodule Ravasta.Model do
  @moduledoc false

  @doc false
  def time(nil), do: nil

  def time(value) when is_binary(value) do
    case DateTime.from_iso8601(value) do
      {:ok, dt, _offset} -> dt
      _ -> nil
    end
  end

  @doc false
  # Copy the keys the struct knows from a decoded JSON map (string keys),
  # parsing the ones named in `times` to DateTime, so new API fields never
  # break us.
  def build(module, map, times \\ []) do
    base = struct(module)

    attrs =
      for key <- Map.keys(base), key != :__struct__, reduce: %{} do
        acc ->
          case Map.fetch(map, Atom.to_string(key)) do
            {:ok, nil} -> acc
            {:ok, value} -> Map.put(acc, key, convert(key in times, value))
            :error -> acc
          end
      end

    struct(base, attrs)
  end

  defp convert(true, value), do: time(value)
  defp convert(false, value), do: value
end

defmodule Ravasta.Model.EmailReceipt do
  @moduledoc "Answer to a send. `replayed` is true when the API replayed a stored answer."
  defstruct [:id, :status, :stream, :test_mode, replayed: false]

  @doc false
  def from_map(map, replayed \\ false),
    do: %{Ravasta.Model.build(__MODULE__, map) | replayed: replayed}
end

defmodule Ravasta.Model.MessageRecipient do
  @moduledoc "One recipient of a message, with its delivery timestamps."
  @times [
    :accepted_at,
    :delivered_at,
    :hard_bounced_at,
    :soft_bounced_at,
    :complained_at,
    :cancelled_at,
    :failed_at
  ]
  defstruct [:email, :type, :status, :reason] ++ @times

  @doc false
  def from_map(map), do: Ravasta.Model.build(__MODULE__, map, @times)
end

defmodule Ravasta.Model.Message do
  @moduledoc "A sent message (`GET /v1/emails/{id}`)."
  defstruct [
    :id,
    :status,
    :stream,
    :from,
    :subject,
    :to,
    :recipient_count,
    :test_mode,
    :submitted_at,
    :reason,
    recipients: []
  ]

  @doc false
  def from_map(map) do
    msg = Ravasta.Model.build(__MODULE__, map, [:submitted_at])
    recipients = Enum.map(map["recipients"] || [], &Ravasta.Model.MessageRecipient.from_map/1)
    %{msg | recipients: recipients}
  end
end

defmodule Ravasta.Model.Event do
  @moduledoc "One delivery event."
  defstruct [:id, :email_id, :type, :stream, :test_mode, :occurred_at, :recipient, :detail]

  @doc false
  def from_map(map), do: Ravasta.Model.build(__MODULE__, map, [:occurred_at])
end

defmodule Ravasta.Model.Page do
  @moduledoc "One page of a list. `next_cursor` is nil when `has_more` is false."
  defstruct [:data, :has_more, :next_cursor]
end

defmodule Ravasta.Model.Usage do
  @moduledoc """
  Usage for the current period. `credit_balance` is prepaid credit that can be
  spent now; `remaining` already counts it. It reads 0 from a server that does
  not send it.
  """
  defstruct [
    :period_start,
    :period_end,
    :emails_submitted,
    :emails_sent,
    :monthly_quota,
    :remaining,
    credit_balance: 0
  ]

  @doc false
  def from_map(map), do: Ravasta.Model.build(__MODULE__, map, [:period_start, :period_end])
end

defmodule Ravasta.Model.DnsRecord do
  @moduledoc "One DNS record a domain needs."
  defstruct [
    :purpose,
    :type,
    :name,
    :value,
    :status,
    :last_checked_at,
    :priority,
    :problem,
    :problem_code
  ]

  @doc false
  def from_map(map), do: Ravasta.Model.build(__MODULE__, map, [:last_checked_at])
end

defmodule Ravasta.Model.Domain do
  @moduledoc "A sending domain."
  defstruct [
    :id,
    :name,
    :status,
    :sending_enabled,
    :created_at,
    :verified_at,
    :last_checked_at,
    dns_records: []
  ]

  @doc false
  def from_map(map) do
    domain = Ravasta.Model.build(__MODULE__, map, [:created_at, :verified_at, :last_checked_at])
    records = Enum.map(map["dns_records"] || [], &Ravasta.Model.DnsRecord.from_map/1)
    %{domain | dns_records: records}
  end
end

defmodule Ravasta.Model.Webhook do
  @moduledoc "A webhook endpoint. `signing_secret` is present only in the response to creating it."
  defstruct [
    :id,
    :url,
    :description,
    :event_types,
    :enabled,
    :created_at,
    :last_event_status,
    :signing_secret
  ]

  @doc false
  def from_map(map), do: Ravasta.Model.build(__MODULE__, map, [:created_at])
end
