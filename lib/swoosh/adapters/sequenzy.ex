defmodule Swoosh.Adapters.Sequenzy do
  @moduledoc ~S"""
  An adapter that sends email using the [Sequenzy Transactional Email API](https://sequenzy.com/docs/api/transactional).

  **This adapter requires an API Client.** Swoosh comes with Hackney, Finch and Req out of the box.
  See the [installation section](https://hexdocs.pm/swoosh/Swoosh.html#module-installation)
  for details.

  ## Example

      # config/runtime.exs
      config :sample, Sample.Mailer,
        adapter: Swoosh.Adapters.Sequenzy,
        api_key: System.fetch_env!("SEQUENZY_API_KEY")

      # lib/sample/mailer.ex
      defmodule Sample.Mailer do
        use Swoosh.Mailer, otp_app: :sample
      end

  Set `:base_url` to send requests to a different host. It defaults to
  `https://api.sequenzy.com`. Leave out the `/api/v1/transactional/send` path,
  which the adapter appends.

  ## Plain-text fallback

  Sequenzy's transactional API accepts an HTML `body` and does not accept a
  separate plain-text field (Sequenzy generates the plain-text part server-side).
  When both `html_body` and `text_body` are set, `html_body` is sent as `body`
  and `text_body` is ignored. When only `text_body` is provided, the adapter
  HTML-escapes the text and wraps it in `<pre>...</pre>`.

  ## Reply-To & Attachments

  Sequenzy supports a single reply-to address. An email with multiple reply-to
  addresses returns `{:error, :multiple_reply_to_not_supported}`.

  Give each attachment a non-empty filename. A missing or empty filename returns
  `{:error, :attachment_filename_required}`. Inline attachments (`type: :inline`)
  pass `contentId` (`attachment.cid` when non-empty, otherwise `attachment.filename`).

  ## Provider Options

  Supported keys in `email.provider_options`:

    * `:slug` (string) - Send a dashboard-managed transactional template by slug
    * `:variables` (map) - Template / merge-tag variables
    * `:preview` (string) - Preview text shown in inbox snippets
    * `:track_as` (string) - Group direct-content sends under a code-managed template slug
    * `:email_type` (string) - Delivery policy (defaults to `"transactional"`)
    * `:subscriber_external_id` (string) - External subscriber ID for single-recipient sends
    * `:tracking_settings` (map or keyword list) - Per-send tracking opt-outs (`open_tracking`, `click_tracking`, `reply_tracking` or camelCase keys, as atoms or strings). Any other value returns `{:error, :invalid_tracking_settings}`
    * `:deliver` (boolean) - When `false`, render and record without delivering
    * `:idempotency_key` (string) - Non-empty string sent as the `Idempotency-Key` request header. Any non-binary, empty/whitespace, or control-character value returns `{:error, :invalid_idempotency_key}`

  ## Delivery results

  When Sequenzy accepts the request, the adapter returns `{:ok, %{id: email_send_id}}`
  (or `{:ok, %{}}` if a 2xx `"success" => true` response omits `emailSendId`).
  If a 2xx response cannot be decoded or lacks `"success" => true`, the adapter
  returns `{:error, {:acceptance_unknown, status, body}}`.
  An HTTP or API failure returns `{:error, {status, body}}`.
  """

  @behaviour Swoosh.Adapter

  alias Swoosh.Attachment
  alias Swoosh.Email

  @base_url "https://api.sequenzy.com"
  @api_endpoint "/api/v1/transactional/send"

  @impl true
  def validate_config(config) do
    if valid_api_key?(config[:api_key]) do
      :ok
    else
      raise ArgumentError,
            "expected [:api_key] to be set to a non-empty printable ASCII string without whitespace"
    end
  end

  defp valid_api_key?(value) do
    is_binary(value) and Regex.match?(~r/\A[!-~]+\z/, value)
  end

  @impl true
  def deliver(%Email{reply_to: [_, _ | _]}, _config) do
    {:error, :multiple_reply_to_not_supported}
  end

  def deliver(%Email{} = email, config) do
    with :ok <- validate_attachment_filenames(email.attachments),
         :ok <- validate_tracking_settings(email.provider_options[:tracking_settings]),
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
      key when is_binary(key) and key != "" -> [{"Idempotency-Key", key} | headers]
      _ -> headers
    end
  end

  defp prepare_payload(%Email{} = email) do
    reply_to = email.reply_to |> List.wrap() |> List.first()

    %{}
    |> put_field(:from, format_recipient(email.from))
    |> put_field(:to, Enum.map(email.to, &format_recipient/1))
    |> put_field(:cc, Enum.map(email.cc, &format_recipient/1))
    |> put_field(:bcc, Enum.map(email.bcc, &format_recipient/1))
    |> put_field(:replyTo, format_recipient(reply_to))
    |> put_field(:subject, non_empty(email.subject))
    |> put_field(:body, prepare_body_html(email))
    |> put_field(:headers, email.headers)
    |> put_field(:attachments, Enum.map(email.attachments, &format_attachment/1))
    |> put_provider_options(email.provider_options)
  end

  defp put_provider_options(payload, options) when is_map(options) do
    payload
    |> put_field(:slug, options[:slug])
    |> put_field(:variables, options[:variables])
    |> put_field(:preview, options[:preview])
    |> put_field(:trackAs, options[:track_as])
    |> put_field(:emailType, options[:email_type])
    |> put_field(:subscriberExternalId, options[:subscriber_external_id])
    |> put_field(:trackingSettings, format_tracking_settings(options[:tracking_settings]))
    |> put_boolean(:deliver, options[:deliver])
  end

  defp put_provider_options(payload, _), do: payload

  @tracking_settings [
    open_tracking: :openTracking,
    click_tracking: :clickTracking,
    reply_tracking: :replyTracking
  ]

  defp validate_tracking_settings(nil), do: :ok
  defp validate_tracking_settings(settings) when is_map(settings), do: :ok

  defp validate_tracking_settings(settings) when is_list(settings) do
    if Keyword.keyword?(settings), do: :ok, else: {:error, :invalid_tracking_settings}
  end

  defp validate_tracking_settings(_settings), do: {:error, :invalid_tracking_settings}

  defp format_tracking_settings(nil), do: nil

  defp format_tracking_settings(settings) do
    settings = Map.new(settings)

    Enum.reduce(@tracking_settings, %{}, fn {snake, camel}, formatted ->
      keys = [snake, camel, Atom.to_string(snake), Atom.to_string(camel)]

      case Enum.find(keys, &Map.has_key?(settings, &1)) do
        nil -> formatted
        key -> put_boolean(formatted, camel, settings[key])
      end
    end)
  end

  defp put_boolean(payload, _key, value) when not is_boolean(value), do: payload
  defp put_boolean(payload, key, value), do: Map.put(payload, key, value)

  defp put_field(payload, _key, value) when value in [nil, [], %{}], do: payload
  defp put_field(payload, key, value), do: Map.put(payload, key, value)

  defp non_empty(""), do: nil
  defp non_empty(value), do: value

  defp prepare_body_html(%Email{html_body: html}) when is_binary(html) and html != "", do: html

  defp prepare_body_html(%Email{text_body: text}) when is_binary(text) and text != "" do
    "<pre>#{escape_html(text)}</pre>"
  end

  defp prepare_body_html(_email), do: nil

  defp escape_html(text) do
    text
    |> String.replace("&", "&amp;")
    |> String.replace("<", "&lt;")
    |> String.replace(">", "&gt;")
    |> String.replace("\"", "&quot;")
    |> String.replace("'", "&#39;")
  end

  defp validate_idempotency_key(nil), do: :ok

  defp validate_idempotency_key(key) when is_binary(key) do
    if String.trim(key) != "" and not Regex.match?(~r/[\r\n\0]/, key) do
      :ok
    else
      {:error, :invalid_idempotency_key}
    end
  end

  defp validate_idempotency_key(_key), do: {:error, :invalid_idempotency_key}

  defp format_recipient(nil), do: nil
  defp format_recipient({name, address}) when name in [nil, ""], do: address

  defp format_recipient({name, address}) do
    sanitized =
      name
      |> String.replace(~r/[\r\n\0]+/, " ")
      |> String.trim()

    cond do
      sanitized == "" ->
        address

      Regex.match?(~r/[\\"<>,;:()@\[\]\.]/, sanitized) ->
        escaped =
          sanitized
          |> String.replace("\\", "\\\\")
          |> String.replace("\"", "\\\"")

        ~s("#{escaped}" <#{address}>)

      true ->
        "#{sanitized} <#{address}>"
    end
  end

  defp format_recipient(address) when is_binary(address), do: address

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
      contentType: attachment.content_type || MIME.from_path(attachment.filename)
    }

    case attachment.type do
      :inline ->
        content_id =
          if is_binary(attachment.cid) and attachment.cid != "" do
            attachment.cid
          else
            attachment.filename
          end

        Map.put(payload, :contentId, content_id)

      :attachment ->
        payload
    end
  end

  defp handle_response({:ok, status, _headers, body}) do
    case Swoosh.json_library().decode(body) do
      {:ok, %{"success" => true} = response} when status in 200..299 ->
        case response["emailSendId"] do
          id when is_binary(id) and id != "" -> {:ok, %{id: id}}
          _ -> {:ok, %{}}
        end

      {:ok, %{"success" => false} = response} ->
        {:error, {status, response}}

      {:ok, decoded} ->
        response_error(status, decoded)

      {:error, _reason} ->
        response_error(status, body)
    end
  end

  defp handle_response({:error, reason}), do: {:error, reason}

  defp response_error(status, body) when status in 200..299 do
    {:error, {:acceptance_unknown, status, body}}
  end

  defp response_error(status, body), do: {:error, {status, body}}
end
