defmodule Ravasta.MockServer do
  @moduledoc """
  A scripted local HTTP server on a free port, written with :gen_tcp.
  Requests are answered with the queued steps in order; the last step
  repeats once the script runs out.
  """

  defmodule Step do
    defstruct status: 200, body: "{}", headers: [], drop: false
  end

  def ok(data, status \\ 200, headers \\ [], pagination \\ nil) do
    body = %{data: data}
    body = if pagination, do: Map.put(body, :pagination, pagination), else: body
    %Step{status: status, body: Jason.encode!(body), headers: headers}
  end

  def err(status, code, opts \\ []) do
    e = %{code: code, message: "boom", request_id: "req_1"}
    e = if opts[:details], do: Map.put(e, :details, opts[:details]), else: e
    %Step{status: status, body: Jason.encode!(%{error: e}), headers: opts[:headers] || []}
  end

  def raw(status, body, headers \\ []), do: %Step{status: status, body: body, headers: headers}
  def drop, do: %Step{drop: true}

  @doc "Start the server. Returns `%{url: ..., agent: ...}`; it stops with the calling process."
  def start(steps) do
    {:ok, agent} = Agent.start_link(fn -> %{steps: steps, requests: []} end)

    {:ok, listen} =
      :gen_tcp.listen(0, [
        :binary,
        active: false,
        reuseaddr: true,
        ip: {127, 0, 0, 1},
        backlog: 64
      ])

    {:ok, port} = :inet.port(listen)
    spawn(fn -> accept_loop(listen, agent) end)
    %{url: "http://127.0.0.1:#{port}", agent: agent}
  end

  @doc "Requests received so far: maps with :method, :path, :headers (lower-case keys), :body."
  def requests(%{agent: agent}), do: Agent.get(agent, & &1.requests)

  defp accept_loop(listen, agent) do
    case :gen_tcp.accept(listen) do
      {:ok, sock} ->
        spawn(fn -> handle(sock, agent) end)
        accept_loop(listen, agent)

      {:error, _} ->
        :ok
    end
  end

  defp handle(sock, agent) do
    case read_request(sock, "") do
      {:ok, req} ->
        step =
          Agent.get_and_update(agent, fn s ->
            i = min(length(s.requests), length(s.steps) - 1)
            {Enum.at(s.steps, i), %{s | requests: s.requests ++ [req]}}
          end)

        respond(sock, step)

      :error ->
        :gen_tcp.close(sock)
    end
  end

  defp respond(sock, %Step{drop: true}), do: :gen_tcp.close(sock)

  defp respond(sock, %Step{} = step) do
    extra = Enum.map(step.headers, fn {k, v} -> "#{k}: #{v}\r\n" end)

    head = [
      "HTTP/1.1 #{step.status} Status\r\n",
      "content-type: application/json\r\n",
      "content-length: #{byte_size(step.body)}\r\n",
      "connection: close\r\n",
      extra,
      "\r\n"
    ]

    :gen_tcp.send(sock, [head, step.body])
    :gen_tcp.close(sock)
  end

  defp read_request(sock, buf) do
    case String.split(buf, "\r\n\r\n", parts: 2) do
      [head, rest] ->
        [request_line | header_lines] = String.split(head, "\r\n")
        [method, path | _] = String.split(request_line, " ")

        headers =
          Map.new(header_lines, fn line ->
            [k, v] = String.split(line, ":", parts: 2)
            {String.downcase(k), String.trim(v)}
          end)

        len = String.to_integer(headers["content-length"] || "0")

        case read_body(sock, rest, len) do
          {:ok, body} -> {:ok, %{method: method, path: path, headers: headers, body: body}}
          :error -> :error
        end

      [_] ->
        case :gen_tcp.recv(sock, 0, 5000) do
          {:ok, data} -> read_request(sock, buf <> data)
          _ -> :error
        end
    end
  end

  defp read_body(_sock, buf, len) when byte_size(buf) >= len, do: {:ok, binary_part(buf, 0, len)}

  defp read_body(sock, buf, len) do
    case :gen_tcp.recv(sock, 0, 5000) do
      {:ok, data} -> read_body(sock, buf <> data, len)
      _ -> :error
    end
  end
end
