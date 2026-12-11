defmodule Swoosh.Adapters.SMTPCom do
  @moduledoc ~S"""
  An adapter that sends email using the SMTP.com API.

  For reference: [SMTP.com API docs](https://www.smtp.com/resources/api-documentation/)

  **This adapter requires an API Client.** Swoosh comes with Hackney, Finch and Req out of the box.
  See the [installation section](https://hexdocs.pm/swoosh/Swoosh.html#module-installation)
  for details.

  ## Configuration options

    * `:api_key` - the API key used with SMTP.com
    * `:channel` - the name of the SMTP.com channel (sender) to send emails through
    * `:base_url` - the URL to use as the API endpoint, defaults to `https://api.smtp.com/v4`

  ## Example

      # config/runtime.exs
      config :sample, Sample.Mailer,
        adapter: Swoosh.Adapters.SMTPCom,
        api_key: System.fetch_env!("SMTPCOM_API_KEY"),
        channel: System.fetch_env!("SMTPCOM_CHANNEL")

      # lib/sample/mailer.ex
      defmodule Sample.Mailer do
        use Swoosh.Mailer, otp_app: :sample
      end

  ## Usage

      import Swoosh.Email

      new()
      |> from({"Tony", "ironman@example.com"})
      |> to({"Thanos", "thanos@example.com"})
      |> reply_to("avengers@example.com")
      |> cc("hulk@example.com")
      |> bcc({"Steve Rogers", "steve.rogers@example.com"})
      |> subject("I'm Ironman")
      |> html_body("<h1>Hello</h1>")
      |> text_body("Hello")
      |> header("X-Custom-Header", "value")

  SMTP.com supports a single reply-to address. Delivering an email with
  multiple reply-to addresses returns `{:error, :multiple_reply_to_not_supported}`.

  ## Delivery results

  On success the adapter returns `{:ok, %{id: message_id}}`, where the message
  id is taken from the API response. If the response does not contain a message
  id, `{:ok, %{}}` is returned.

  An API failure returns `{:error, {status, body}}`. The body is decoded when it
  contains valid JSON. Transport errors are returned by the API client.
  """

  use Swoosh.Adapter, required_config: [:api_key, :channel]

  alias Swoosh.{Attachment, Email}

  @base_url "https://api.smtp.com/v4"
  @api_endpoint "/messages"

  @impl true
  def deliver(email, config \\ [])

  def deliver(%Email{reply_to: [_, _ | _]}, _config) do
    {:error, :multiple_reply_to_not_supported}
  end

  def deliver(%Email{} = email, config) do
    body = email |> prepare_body(config) |> Swoosh.json_library().encode!()
    url = [base_url(config), @api_endpoint]

    url
    |> Swoosh.ApiClient.post(prepare_headers(config), body, email)
    |> handle_response()
  end

  defp base_url(config), do: config[:base_url] || @base_url

  defp prepare_headers(config) do
    [
      {"User-Agent", "swoosh/#{Swoosh.version()}"},
      {"Content-Type", "application/json"},
      {"Accept", "application/json"},
      {"Authorization", "Bearer #{config[:api_key]}"}
    ]
  end

  defp handle_response({:ok, status, _headers, body}) when status in 200..299 do
    {:ok, parse_success(body)}
  end

  defp handle_response({:ok, status, _headers, body}) do
    case Swoosh.json_library().decode(body) do
      {:ok, error} -> {:error, {status, error}}
      {:error, _} -> {:error, {status, body}}
    end
  end

  defp handle_response({:error, reason}), do: {:error, reason}

  # SMTP.com v4 responds with `{"status": "success", "data": {"message": "accepted, msg_id: <id>"}}`.
  # A `data.msg_id` field, as described by the official JavaScript client, is read first.
  defp parse_success(body) do
    case Swoosh.json_library().decode(body) do
      {:ok, %{"data" => %{"msg_id" => id}}} when is_binary(id) and id != "" ->
        %{id: id}

      {:ok, %{"data" => %{"message" => message}}} when is_binary(message) ->
        case Regex.run(~r/msg_id:\s*(\S+)/, message) do
          [_, id] -> %{id: id}
          nil -> %{}
        end

      _ ->
        %{}
    end
  end

  defp prepare_body(email, config) do
    %{
      "channel" => config[:channel],
      "recipients" => prepare_recipients(email),
      "originator" => prepare_originator(email),
      "subject" => email.subject,
      "body" => prepare_email_body(email)
    }
    |> prepare_custom_headers(email)
  end

  defp prepare_recipients(email) do
    %{}
    |> put_addresses("to", email.to)
    |> put_addresses("cc", email.cc)
    |> put_addresses("bcc", email.bcc)
  end

  defp put_addresses(map, _key, []), do: map

  defp put_addresses(map, key, recipients),
    do: Map.put(map, key, Enum.map(recipients, &address/1))

  defp prepare_originator(email) do
    reply_to = email.reply_to |> List.wrap() |> List.first()

    originator = %{"from" => address(email.from)}

    case reply_to do
      nil -> originator
      reply_to -> Map.put(originator, "reply_to", address(reply_to))
    end
  end

  defp address({name, address}) when name in [nil, ""], do: %{"address" => address}
  defp address({name, address}), do: %{"name" => name, "address" => address}

  defp prepare_email_body(email) do
    %{}
    |> prepare_parts(email)
    |> prepare_attachments(email)
  end

  defp prepare_parts(body, %{text_body: text, html_body: html}) do
    parts =
      for {type, content} <- [{"text/plain", text}, {"text/html", html}], content != nil do
        %{"type" => type, "charset" => "UTF-8", "content" => content}
      end

    case parts do
      [] -> body
      parts -> Map.put(body, "parts", parts)
    end
  end

  defp prepare_attachments(body, %{attachments: []}), do: body

  defp prepare_attachments(body, %{attachments: attachments}) do
    Map.put(body, "attachments", Enum.map(attachments, &prepare_attachment/1))
  end

  defp prepare_attachment(%Attachment{} = attachment) do
    prepared = %{
      "type" => attachment.content_type || MIME.from_path(attachment.filename || ""),
      "filename" => attachment.filename,
      "encoding" => "base64",
      "content" => Attachment.get_content(attachment, :base64),
      "disposition" => Atom.to_string(attachment.type)
    }

    case attachment.type do
      :inline -> Map.put(prepared, "cid", attachment.cid || attachment.filename)
      :attachment -> prepared
    end
  end

  defp prepare_custom_headers(body, %{headers: headers}) when map_size(headers) == 0, do: body

  defp prepare_custom_headers(body, %{headers: headers}),
    do: Map.put(body, "custom_headers", headers)
end
