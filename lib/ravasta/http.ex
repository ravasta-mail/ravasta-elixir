defmodule Ravasta.HTTP do
  @moduledoc false
  # Request execution with retries, and the default `:httpc` transport.

  @backoff_base 0.5
  @backoff_cap 8.0
  @max_retry_after 60.0

  @doc false
  def request(%Ravasta{} = client, method, path, opts \\ []) do
    query = for {k, v} <- Keyword.get(opts, :query, []), v != nil, do: {k, v}
    url = client.base_url <> "/v1" <> path <> query_string(query)
    body = Keyword.get(opts, :body)
    key = Keyword.get(opts, :idempotency_key)

    headers =
      [
        {"authorization", "Bearer " <> client.key_fun.()},
        {"user-agent", "ravasta-elixir/" <> Ravasta.version()},
        {"accept", "application/json"}
      ] ++
        if(body != nil, do: [{"content-type", "application/json"}], else: []) ++
        if(key, do: [{"idempotency-key", key}], else: [])

    payload = if body != nil, do: Jason.encode!(body)
    repeatable = Keyword.get(opts, :repeatable, false)
    attempt(client, method, url, headers, payload, repeatable, 0)
  end

  defp attempt(client, method, url, headers, payload, repeatable, n) do
    last? = n >= client.max_retries

    case safe_transport(client, method, url, headers, payload) do
      {:ok, status, resp_headers, raw} when status >= 200 and status < 300 ->
        decode_success(status, resp_headers, raw)

      {:ok, status, resp_headers, raw} ->
        error = Ravasta.Error.from_response(status, resp_headers, raw)

        if not last? and retry?(error, repeatable) do
          client.sleep.(error.retry_after || backoff(n))
          attempt(client, method, url, headers, payload, repeatable, n + 1)
        else
          {:error, error}
        end

      {:error, reason} ->
        if repeatable and not last? do
          client.sleep.(backoff(n))
          attempt(client, method, url, headers, payload, repeatable, n + 1)
        else
          {:error, Ravasta.Error.connection(reason)}
        end
    end
  end

  defp safe_transport(client, method, url, headers, payload) do
    client.transport.(method, url, headers, payload, client.timeout)
  catch
    :exit, reason -> {:error, reason}
    :error, reason -> {:error, reason}
  end

  defp decode_success(status, headers, raw) do
    cond do
      raw == "" ->
        {:ok, %{}, headers}

      true ->
        case Jason.decode(raw) do
          {:ok, %{} = decoded} ->
            {:ok, decoded, headers}

          _ ->
            {:error,
             %Ravasta.Error{
               type: :api,
               status: status,
               code: "unexpected_response",
               message: "#{status} unexpected_response: body is not a JSON object"
             }}
        end
    end
  end

  defp retry?(%{status: 429, retry_after: ra}, _repeatable),
    do: ra == nil or ra <= @max_retry_after

  defp retry?(%{status: status}, repeatable), do: status >= 500 and repeatable

  @doc false
  # Exponential with full jitter: uniform(0, min(8, 0.5 * 2^attempt)) seconds.
  def backoff(attempt) do
    :rand.uniform() * min(@backoff_cap, @backoff_base * :math.pow(2, attempt))
  end

  @doc false
  def sleep(seconds), do: Process.sleep(round(seconds * 1000))

  @doc false
  def unwrap!({:ok, value}), do: value
  def unwrap!({:error, %Ravasta.Error{} = error}), do: raise(error)

  defp query_string([]), do: ""
  defp query_string(pairs), do: "?" <> URI.encode_query(pairs)

  @doc false
  def path_id(id), do: URI.encode(to_string(id), &URI.char_unreserved?/1)

  # --- default transport: Erlang's built-in :httpc ----------------------

  @doc false
  def httpc(method, url, headers, body, timeout) do
    {:ok, _} = Application.ensure_all_started(:inets)
    {:ok, _} = Application.ensure_all_started(:ssl)

    uri = URI.parse(url)

    with {:ok, ssl_opts} <- ssl_options(uri) do
      http_opts =
        [timeout: timeout, connect_timeout: timeout, autoredirect: false] ++ ssl_opts

      charlist_headers =
        for {k, v} <- headers, k != "content-type", do: {to_charlist(k), to_charlist(v)}

      charlist_headers = [{~c"connection", ~c"close"} | charlist_headers]

      request =
        case body do
          nil -> {to_charlist(url), charlist_headers}
          _ -> {to_charlist(url), charlist_headers, ~c"application/json", body}
        end

      case :httpc.request(method, request, http_opts, body_format: :binary) do
        {:ok, {{_, status, _}, resp_headers, resp_body}} ->
          {:ok, status, normalize_headers(resp_headers), resp_body}

        {:error, reason} ->
          {:error, reason}
      end
    end
  end

  defp normalize_headers(list) do
    Map.new(list, fn {k, v} -> {k |> to_string() |> String.downcase(), to_string(v)} end)
  end

  # :httpc does not verify TLS peers by default; do it explicitly.
  defp ssl_options(%URI{scheme: "https", host: host}) do
    if Code.ensure_loaded?(:public_key) and function_exported?(:public_key, :cacerts_get, 0) do
      {:ok,
       [
         ssl: [
           verify: :verify_peer,
           cacerts: :public_key.cacerts_get(),
           server_name_indication: to_charlist(host),
           customize_hostname_check: [
             match_fun: :public_key.pkix_verify_hostname_match_fun(:https)
           ]
         ]
       ]}
    else
      {:error, :no_ca_store}
    end
  end

  defp ssl_options(_), do: {:ok, []}
end
