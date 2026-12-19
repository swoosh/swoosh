defmodule Swoosh.Adapters.Teneo do
  @moduledoc ~S"""
  An adapter that sends email using the Teneo relay submission API.

  Teneo is a Belgian SMTP relay. The submission API sends over HTTPS and uses the
  same relay account, IP addresses and delivery log as SMTP.

  For reference: [Teneo submission API](https://console.teneo.be/docs/send-api)

  **This adapter requires an API Client.** Swoosh comes with Hackney, Finch and Req out of the box.
  See the [installation section](https://hexdocs.pm/swoosh/Swoosh.html#module-installation)
  for details.

  ## Example

      # config/config.exs
      config :sample, Sample.Mailer,
        adapter: Swoosh.Adapters.Teneo,
        username: "mailclass-orders@tlsrelay.teneo.be",
        password: "my-relay-password",
        mailclass: "orders"

      # lib/sample/mailer.ex
      defmodule Sample.Mailer do
        use Swoosh.Mailer, otp_app: :sample
      end

  The login and password are the ones of a relay account in the Teneo console. The same
  login and password work for SMTP. The mail class is the part of the login between
  `mailclass-` and `@`. Every message needs it: the API accepts and then discards a
  message without a mail class.

  The submission API has no token. The login and password are sent in the JSON body of
  every request, so the adapter always talks to `https://tlsrelay.teneo.be` over https
  unless you set `:base_url`.

  ## Using with provider options

      import Swoosh.Email

      new()
      |> from({"Your Company", "orders@yourdomain.be"})
      |> to("jan@example.be")
      |> subject("Your order 4821 has shipped")
      |> html_body("<p>Your order is on its way.</p>")
      |> put_provider_option(:tag, "shipping")
      |> put_provider_option(:metadata, %{order_id: "4821"})
      |> put_provider_option(:idempotence_key, "order-4821-shipped")

  ## Provider Options

    * `tag` (string) - a label for the message. Sent as the `X-Tag` header and returned in
      the delivered, bounced, expired, dropped and complained webhook events.

    * `metadata` (map) - custom data. Sent as the `X-Metadata` header, encoded as JSON, and
      returned in the same webhook events as `tag`. Teneo keeps at most 1000 bytes.

    * `idempotence_key` (string) - any string unique to this message. A second request with
      the same key within 4 hours is not sent again. Use it whenever you retry.

  `X-Tag` and `X-Metadata` can also be set with `Swoosh.Email.header/3`. A header set that
  way is not overwritten by the provider options.

  ## Responses

  The API answers HTTP 200 for almost every request, including errors, and the answer can
  carry a `text/html` content type although the body is JSON. The adapter decodes the body
  itself and checks `success`:

    * `{:ok, %{id: message_id}}` when the message was accepted. `message_id` is the
      Message-ID of the accepted message.
    * `{:error, {status, body}}` when it was not. For an answer with `"success": 0`, `body`
      is the decoded JSON, for example `%{"success" => 0, "error" => "incorrect username/password",
      "result_reason" => "request_error"}`.

  ## Line breaks

  The relay takes header values as they are. `deliver/2` returns `{:error, reason}` without
  sending for control characters in addresses and header names, and for line breaks or NUL
  in the subject, header values, the `tag` option, display names and attachment filenames,
  content types and content IDs.

  ## Attachments

  Attachments are sent base64 encoded. The API treats an attachment as inline unless told
  otherwise, so the adapter sends `content_disposition` explicitly. For an inline image,
  use `type: :inline` with a `cid`, written without angle brackets. An inline attachment
  without a `cid` uses its filename.

      attachment(
        Swoosh.Attachment.new({:data, File.read!("logo.png")},
          filename: "logo.png",
          content_type: "image/png",
          type: :inline,
          cid: "logo@yourdomain.be"
        )
      )

  The `From` domain must be one of the authenticated domains of your Teneo account, or the
  message is not signed.
  """

  use Swoosh.Adapter, required_config: [:username, :password, :mailclass]

  alias Swoosh.Email
  alias Swoosh.Email.Validation

  @base_url "https://tlsrelay.teneo.be"
  @api_endpoint "/api/v1/send.json"

  defp base_url(config), do: config[:base_url] || @base_url

  @impl true
  def deliver(%Email{} = email, config \\ []) do
    # The relay takes header values as they are, so a line break would start a new header
    with :ok <- Validation.for_mail(email),
         :ok <- validate_tag(email) do
      send_email(email, config)
    end
  end

  defp send_email(email, config) do
    headers = [
      {"Accept", "application/json"},
      {"Content-Type", "application/json"},
      {"User-Agent", "swoosh/#{Swoosh.version()}"}
    ]

    body = email |> prepare_body(config) |> Swoosh.json_library().encode!()
    url = [base_url(config), @api_endpoint]

    case Swoosh.ApiClient.post(url, headers, body, email) do
      {:ok, code, _headers, body} -> parse_response(code, body)
      {:error, reason} -> {:error, reason}
    end
  end

  defp validate_tag(email) do
    tag = tag_option(email)

    if tag && String.contains?(tag, ["\r", "\n", <<0>>]) do
      {:error, {:invalid_header, "X-Tag"}}
    else
      :ok
    end
  end

  defp parse_response(code, body) do
    case Swoosh.json_library().decode(body) do
      {:ok, %{"success" => 1} = response} when code in 200..299 ->
        {:ok, %{id: response["message_id"]}}

      {:ok, response} ->
        {:error, {code, response}}

      {:error, _} ->
        {:error, {code, body}}
    end
  end

  defp prepare_body(email, config) do
    %{
      "username" => config[:username],
      "password" => config[:password],
      "message" => prepare_message(email, config)
    }
  end

  defp prepare_message(email, config) do
    %{"mailclass" => config[:mailclass]}
    |> prepare_from(email)
    |> prepare_recipients("to", email.to)
    |> prepare_recipients("cc", email.cc)
    |> prepare_bcc(email)
    |> prepare_subject(email)
    |> prepare_text(email)
    |> prepare_html(email)
    |> prepare_headers(email)
    |> prepare_idempotence_key(email)
    |> prepare_attachments(email)
  end

  defp prepare_from(message, %Email{from: {name, address}}) do
    message
    |> Map.put("from_email", address)
    |> put_present("from_name", name)
  end

  defp prepare_from(message, _email), do: message

  defp prepare_recipients(message, _key, []), do: message

  defp prepare_recipients(message, key, recipients) do
    Map.put(message, key, Enum.map(recipients, &format_recipient/1))
  end

  defp format_recipient({name, address}) do
    put_present(%{"email" => address}, "name", name)
  end

  defp prepare_bcc(message, %Email{bcc: []}), do: message

  defp prepare_bcc(message, %Email{bcc: bcc}) do
    Map.put(message, "bcc", Enum.map(bcc, fn {_name, address} -> address end))
  end

  defp prepare_subject(message, %Email{subject: subject}),
    do: put_present(message, "subject", subject)

  defp prepare_text(message, %Email{text_body: text}), do: put_present(message, "text", text)

  defp prepare_html(message, %Email{html_body: html}), do: put_present(message, "html", html)

  defp prepare_headers(message, email) do
    headers =
      email.headers
      |> put_reply_to_header(email.reply_to)
      |> put_new_header("X-Tag", tag_option(email))
      |> put_new_header("X-Metadata", metadata_option(email))

    if map_size(headers) == 0, do: message, else: Map.put(message, "headers", headers)
  end

  defp put_reply_to_header(headers, nil), do: headers
  defp put_reply_to_header(headers, []), do: headers

  defp put_reply_to_header(headers, reply_to) do
    value = reply_to |> List.wrap() |> Enum.map_join(", ", &format_address_header/1)
    put_new_header(headers, "Reply-To", value)
  end

  defp tag_option(%Email{provider_options: %{tag: tag}}) when is_binary(tag) and tag != "",
    do: tag

  defp tag_option(_email), do: nil

  defp metadata_option(%Email{provider_options: %{metadata: metadata}})
       when is_map(metadata) and map_size(metadata) > 0 do
    Swoosh.json_library().encode!(metadata)
  end

  defp metadata_option(_email), do: nil

  # A header set with Email.header/3 wins over the provider option.
  defp put_new_header(headers, _name, nil), do: headers

  defp put_new_header(headers, name, value) do
    if Enum.any?(headers, fn {key, _value} -> String.downcase(key) == String.downcase(name) end) do
      headers
    else
      Map.put(headers, name, value)
    end
  end

  defp prepare_idempotence_key(message, %Email{provider_options: %{idempotence_key: key}})
       when is_binary(key) and key != "" do
    Map.put(message, "idempotence_key", key)
  end

  defp prepare_idempotence_key(message, _email), do: message

  defp prepare_attachments(message, %Email{attachments: []}), do: message

  defp prepare_attachments(message, %Email{attachments: attachments}) do
    Map.put(message, "attachments", Enum.map(attachments, &format_attachment/1))
  end

  defp format_attachment(attachment) do
    %{
      "filename" => attachment.filename,
      "content_type" => attachment.content_type || MIME.from_path(attachment.filename || ""),
      "content_base64" => Swoosh.Attachment.get_content(attachment, :base64),
      "content_disposition" => Atom.to_string(attachment.type)
    }
    |> put_present("content_id", content_id(attachment))
  end

  defp content_id(%{type: :inline, cid: nil, filename: filename}), do: filename
  defp content_id(%{cid: cid}), do: cid

  defp format_address_header({name, address}) when name in [nil, ""], do: address
  defp format_address_header({name, address}), do: "#{encode_display_name(name)} <#{address}>"
  defp format_address_header(address) when is_binary(address), do: address

  defp encode_display_name(name) do
    if printable_ascii?(name) do
      ~s("#{name |> String.replace("\\", "\\\\") |> String.replace("\"", "\\\"")}")
    else
      "=?UTF-8?B?#{Base.encode64(name)}?="
    end
  end

  defp printable_ascii?(string),
    do: string |> :binary.bin_to_list() |> Enum.all?(&(&1 in 32..126))

  defp put_present(map, _key, nil), do: map
  defp put_present(map, _key, ""), do: map
  defp put_present(map, key, value), do: Map.put(map, key, value)
end
