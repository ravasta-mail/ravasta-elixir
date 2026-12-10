defmodule Ravasta.Emails do
  @moduledoc """
  Send emails and read them back.

  A send is either written content (`:subject` with `:html`, `:text` or both)
  or a template (`:template_id`, with `:template_data` for its merge tags:
  `first_name`, `last_name`, `email`, `fields`). A template send carries no
  `:subject`, `:html` or `:text`.

  Params are a map or keyword list with atom keys: `:from`, `:to`, `:cc`,
  `:bcc`, `:reply_to` (a string or a list), `:subject`, `:html`, `:text`,
  `:headers`, `:tags`, `:stream`, `:template_id`, `:template_data`,
  `:attachments` (see `attachment/3`). `nil` values are left out.

  Sends always carry an `Idempotency-Key`: yours (`idempotency_key:` option) or
  a random `ravasta-elixir-...` one, reused on every retry.
  """

  alias Ravasta.HTTP
  alias Ravasta.Model.{EmailReceipt, Message}

  @doc """
  Build an attachment entry from raw bytes (base64-encoded for the wire).
  Options: `:content_type`, `:content_id` (a picture inside the HTML).
  """
  @spec attachment(String.t(), binary(), keyword()) :: map()
  def attachment(filename, content, opts \\ []) when is_binary(content) do
    %{filename: filename, content: Base.encode64(content)}
    |> put_opt(:content_type, opts[:content_type])
    |> put_opt(:content_id, opts[:content_id])
  end

  @doc "Queue one email."
  @spec send(Ravasta.t(), map() | keyword(), keyword()) ::
          {:ok, EmailReceipt.t()} | {:error, Ravasta.Error.t()}
  def send(client, params, opts \\ []) do
    result =
      HTTP.request(client, :post, "/emails",
        body: body(params),
        idempotency_key: opts[:idempotency_key] || new_key(),
        repeatable: true
      )

    with {:ok, data, headers} <- result do
      {:ok, EmailReceipt.from_map(data["data"], replayed?(headers))}
    end
  end

  @doc "Like `send/3` but returns the receipt or raises `Ravasta.Error`."
  def send!(client, params, opts \\ []), do: HTTP.unwrap!(send(client, params, opts))

  @doc "Queue up to 100 emails, all or nothing; one receipt each, in order."
  @spec send_batch(Ravasta.t(), [map() | keyword()], keyword()) ::
          {:ok, [EmailReceipt.t()]} | {:error, Ravasta.Error.t()}
  def send_batch(client, emails, opts \\ []) when is_list(emails) do
    result =
      HTTP.request(client, :post, "/emails/batch",
        body: %{emails: Enum.map(emails, &body/1)},
        idempotency_key: opts[:idempotency_key] || new_key(),
        repeatable: true
      )

    with {:ok, data, headers} <- result do
      replayed = replayed?(headers)
      {:ok, Enum.map(data["data"], &EmailReceipt.from_map(&1, replayed))}
    end
  end

  @doc "Like `send_batch/3` but raises `Ravasta.Error`."
  def send_batch!(client, emails, opts \\ []), do: HTTP.unwrap!(send_batch(client, emails, opts))

  @doc "Fetch one message with its recipients."
  @spec get(Ravasta.t(), String.t()) :: {:ok, Message.t()} | {:error, Ravasta.Error.t()}
  def get(client, email_id) do
    with {:ok, data, _} <-
           HTTP.request(client, :get, "/emails/" <> HTTP.path_id(email_id), repeatable: true) do
      {:ok, Message.from_map(data["data"])}
    end
  end

  @doc "Like `get/2` but raises `Ravasta.Error`."
  def get!(client, email_id), do: HTTP.unwrap!(get(client, email_id))

  defp body(params) do
    for {k, v} <- params, v != nil, into: %{}, do: {k, v}
  end

  defp replayed?(headers), do: Map.get(headers, "idempotent-replayed") == "true"

  defp new_key,
    do: "ravasta-elixir-" <> Base.encode16(:crypto.strong_rand_bytes(16), case: :lower)

  defp put_opt(map, _key, nil), do: map
  defp put_opt(map, key, value), do: Map.put(map, key, value)
end
