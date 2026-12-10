defmodule Ravasta.FieldError do
  @moduledoc "One invalid input field (an entry of the error envelope's `details`)."
  defstruct [:field, :message]
  @type t :: %__MODULE__{field: String.t(), message: String.t()}
end

defmodule Ravasta.Error do
  @moduledoc """
  The error every call returns (as `{:error, error}`) or raises (bang variants).

  `type` is one of `:bad_request`, `:authentication`, `:permission_denied`,
  `:not_found`, `:conflict`, `:validation`, `:rate_limit`, `:server`, `:api`
  (any other non-2xx status) or `:connection` (no HTTP answer: DNS, TCP, TLS,
  timeout; `status` is `nil`).

  Fields: `status`, `code` (the API's stable `error.code`), `message`,
  `request_id`, `details` (a list of `Ravasta.FieldError`), `resource_id` and
  `retry_after` (seconds, from `Retry-After`). The API key never appears here.
  """

  @type type ::
          :bad_request
          | :authentication
          | :permission_denied
          | :not_found
          | :conflict
          | :validation
          | :rate_limit
          | :server
          | :api
          | :connection

  defexception [
    :type,
    :status,
    :code,
    :message,
    :request_id,
    :resource_id,
    :retry_after,
    details: []
  ]

  @type t :: %__MODULE__{}

  @doc false
  def type_for(400), do: :bad_request
  def type_for(401), do: :authentication
  def type_for(403), do: :permission_denied
  def type_for(404), do: :not_found
  def type_for(409), do: :conflict
  def type_for(422), do: :validation
  def type_for(429), do: :rate_limit
  def type_for(status) when status >= 500, do: :server
  def type_for(_), do: :api

  @doc false
  def connection(reason) do
    %__MODULE__{
      type: :connection,
      code: "connection_error",
      message: "connection failed: " <> reason_text(reason)
    }
  end

  @doc false
  def from_response(status, headers, raw) do
    request_id = Map.get(headers, "x-request-id")
    {code, message, request_id, details, resource_id} = envelope(raw, status, request_id)
    suffix = if request_id, do: " (request #{request_id})", else: ""

    %__MODULE__{
      type: type_for(status),
      status: status,
      code: code,
      message: "#{status} #{code}: #{message}#{suffix}",
      request_id: request_id,
      details: details,
      resource_id: resource_id,
      retry_after: retry_after(headers)
    }
  end

  defp envelope(raw, status, header_request_id) do
    default = {"unexpected_response", "HTTP #{status}", header_request_id, [], nil}

    case Jason.decode(raw) do
      {:ok, %{"error" => %{"code" => code, "message" => message} = env}}
      when is_binary(code) and is_binary(message) ->
        {code, message, env["request_id"] || header_request_id, details(env["details"]),
         env["resource_id"]}

      _ ->
        default
    end
  end

  defp details(list) when is_list(list) do
    for %{"field" => field, "message" => message} <- list do
      %Ravasta.FieldError{field: field, message: message}
    end
  end

  defp details(_), do: []

  defp retry_after(headers) do
    with value when is_binary(value) <- Map.get(headers, "retry-after"),
         {seconds, ""} <- Float.parse(String.trim(value)) do
      seconds
    else
      _ -> nil
    end
  end

  defp reason_text(reason) when is_atom(reason), do: Atom.to_string(reason)
  defp reason_text({:failed_connect, _}), do: "could not connect"
  defp reason_text({tag, _}) when is_atom(tag), do: Atom.to_string(tag)
  defp reason_text(_), do: "unknown error"
end
