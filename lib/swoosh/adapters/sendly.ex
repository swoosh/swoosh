defmodule Swoosh.Adapters.Sendly do
  @moduledoc ~S"""
  An adapter that sends email using the [Sendly API](https://docs.sendly.now/api-reference/emails/v1SendEmail).

  **This adapter requires an API Client.** Swoosh comes with Hackney, Finch and Req out of the box.
  See the [installation section](https://hexdocs.pm/swoosh/Swoosh.html#module-installation)
  for details.

  ## Example

      # config/runtime.exs
      config :sample, Sample.Mailer,
        adapter: Swoosh.Adapters.Sendly,
        api_key: System.fetch_env!("SENDLY_API_KEY")

      # lib/sample/mailer.ex
      defmodule Sample.Mailer do
        use Swoosh.Mailer, otp_app: :sample
      end

  The From address must belong to a domain that is verified in the Sendly project,
  otherwise Sendly refuses the send with a 403. Set `:base_url` to send requests to
  a different host. It defaults to `https://api.sendly.now`. Leave out the
  `/api/v1/emails` path, which the adapter appends.

  ## Recipients

  Sendly queues one message for exactly one `to` address, and Cc and Bcc addresses
  are copied on that message. An email with more than one `to` address returns
  `{:error, :multiple_to_not_supported}`. Cc and Bcc take plain addresses, so their
  display names are not sent.

  Sendly supports a single reply-to address. An email with multiple reply-to
  addresses returns `{:error, :multiple_reply_to_not_supported}`. Its display name
  is not sent.

  ## Body

  Sendly takes a single `body`. The adapter sends `html_body` when it is set and
  `text_body` otherwise, so `text_body` is ignored when both are set.

  ## Headers and attachments

  Sendly writes From, To, Cc, Bcc, Reply-To, Subject, Date, Message-ID and a few
  other headers itself, and answers a 422 without sending when `Swoosh.Email.header/3`
  sets one of them. Set those through their `Swoosh.Email` functions. See the
  [`headers` field](https://docs.sendly.now/api-reference/emails/v1SendEmail) for the
  full list.

  Give each attachment a filename. A missing or empty filename returns
  `{:error, :attachment_filename_required}`. An inline attachment (`type: :inline`)
  sends its `cid`, or its filename when it has none, as the content ID.

  ## Provider Options

  Supported keys in `email.provider_options`:

    * `:idempotency_key` (string) - Sent as the `Idempotency-Key` header, 1 to 255 characters. A retry with the same key and the same email returns the first receipt instead of sending again. Any other value returns `{:error, :invalid_idempotency_key}`
    * `:tags` (list of strings) - Up to 10 tags of letters, digits, `_` and `-`
    * `:priority` (string) - `"high"`, `"normal"` or `"bulk"`, which sets where the email waits when Sendly is pacing your sending
    * `:list_unsubscribe` (string) - An https URL that handles a one-click unsubscribe, sent as the `List-Unsubscribe` headers

  Sendly checks these values. A value it does not accept comes back as a 422 and
  nothing is sent.

  ## Delivery results

  When Sendly queues the email it answers 202, and the adapter returns
  `{:ok, %{id: id}}` with the id of the email in Sendly. The email has not been
  delivered at that point. Its later states arrive through Sendly webhooks.

  An HTTP or API failure returns `{:error, {status, body}}`. The body is decoded
  when it contains valid JSON. Transport errors are returned by the API client.

  A 5xx response or a transport error, such as a receive timeout, can also happen
  after Sendly has queued the email. Retry these with the same `:idempotency_key`
  so the email is sent once.
  """

  @behaviour Swoosh.Adapter

  alias Swoosh.Attachment
  alias Swoosh.Email
  alias Swoosh.Email.Validation

  @base_url "https://api.sendly.now"
  @api_endpoint "/api/v1/emails"

  @impl true
  def validate_config(config) do
    if valid_api_key?(config[:api_key]) do
      :ok
    else
      raise ArgumentError,
            "expected [:api_key] to be set to a non-empty printable ASCII string without whitespace"
    end
  end

  # HTTP clients can echo a rejected header value, key included, in their errors
  defp valid_api_key?(value) do
    is_binary(value) and Regex.match?(~r/\A[!-~]+\z/, value)
  end

  @impl true
  def deliver(%Email{to: [_, _ | _]}, _config) do
    {:error, :multiple_to_not_supported}
  end

  def deliver(%Email{reply_to: [_, _ | _]}, _config) do
    {:error, :multiple_reply_to_not_supported}
  end

  def deliver(%Email{} = email, config) do
    with :ok <- Validation.for_mail(email),
         :ok <- validate_attachment_filenames(email.attachments),
         :ok <- validate_idempotency_key(email.provider_options[:idempotency_key]) do
      url = "#{base_url(config)}#{@api_endpoint}"
      headers = prepare_request_headers(config, email)
      body = email |> prepare_payload() |> Swoosh.json_library().encode!()

      url
      |> Swoosh.ApiClient.post(headers, body, email)
      |> handle_response()
    end
  end

  defp base_url(config) do
    case String.trim_trailing(config[:base_url] || "", "/") do
      "" -> @base_url
      base_url -> base_url
    end
  end

  defp prepare_request_headers(config, %Email{provider_options: provider_options}) do
    headers = [
      {"Accept", "application/json"},
      {"Content-Type", "application/json"},
      {"Authorization", "Bearer #{config[:api_key]}"}
    ]

    case provider_options[:idempotency_key] do
      key when is_binary(key) -> [{"Idempotency-Key", key} | headers]
      _ -> headers
    end
  end

  defp prepare_payload(%Email{} = email) do
    reply_to = email.reply_to |> List.wrap() |> List.first()

    %{from: format_sender(email.from)}
    |> put_field(:to, email.to |> List.first() |> format_recipient())
    |> put_field(:cc, Enum.map(email.cc, &address/1))
    |> put_field(:bcc, Enum.map(email.bcc, &address/1))
    |> put_field(:reply, address(reply_to))
    |> put_field(:subject, email.subject)
    |> put_field(:body, body(email))
    |> put_field(:headers, email.headers)
    |> put_field(:attachments, Enum.map(email.attachments, &format_attachment/1))
    |> put_field(:tags, email.provider_options[:tags])
    |> put_field(:priority, email.provider_options[:priority])
    |> put_field(:listUnsubscribe, email.provider_options[:list_unsubscribe])
  end

  defp put_field(payload, _key, value) when value in [nil, "", [], %{}], do: payload
  defp put_field(payload, key, value), do: Map.put(payload, key, value)

  defp body(%Email{html_body: html}) when is_binary(html) and html != "", do: html
  defp body(%Email{text_body: text}), do: text

  defp address(nil), do: nil
  defp address({_name, address}), do: address

  defp format_sender({name, address}) when name in [nil, ""], do: address
  defp format_sender({name, address}), do: %{email: address, name: name}

  defp format_recipient(nil), do: nil
  defp format_recipient({name, address}) when name in [nil, ""], do: address
  defp format_recipient({name, address}), do: %{email: address, name: name}

  defp validate_idempotency_key(nil), do: :ok

  defp validate_idempotency_key(key) when is_binary(key) do
    if String.length(key) in 1..255 and not Regex.match?(~r/[\x00-\x1f\x7f]/, key) do
      :ok
    else
      {:error, :invalid_idempotency_key}
    end
  end

  defp validate_idempotency_key(_key), do: {:error, :invalid_idempotency_key}

  defp validate_attachment_filenames(attachments) do
    if Enum.all?(attachments, fn %{filename: name} -> is_binary(name) and name != "" end) do
      :ok
    else
      {:error, :attachment_filename_required}
    end
  end

  defp format_attachment(%Attachment{} = attachment) do
    payload = %{
      filename: attachment.filename,
      content: Attachment.get_content(attachment, :base64),
      contentType: attachment.content_type || MIME.from_path(attachment.filename),
      disposition: Atom.to_string(attachment.type)
    }

    case attachment.type do
      :inline -> Map.put(payload, :contentId, content_id(attachment))
      :attachment -> payload
    end
  end

  defp content_id(%Attachment{cid: cid}) when is_binary(cid) and cid != "", do: cid
  defp content_id(%Attachment{filename: filename}), do: filename

  defp handle_response({:ok, status, _headers, body}) when status in 200..299 do
    case Swoosh.json_library().decode(body) do
      {:ok, %{"id" => id}} when is_binary(id) and id != "" -> {:ok, %{id: id}}
      _ -> {:ok, %{}}
    end
  end

  defp handle_response({:ok, status, _headers, body}) do
    case Swoosh.json_library().decode(body) do
      {:ok, decoded} -> {:error, {status, decoded}}
      {:error, _reason} -> {:error, {status, body}}
    end
  end

  defp handle_response({:error, reason}), do: {:error, reason}
end
