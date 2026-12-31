defmodule Swoosh.Adapters.AmazonSESV2 do
  @moduledoc ~S"""
  An adapter that sends email using the [SendEmail](https://docs.aws.amazon.com/ses/latest/APIReference-V2/API_SendEmail.html)
  action of the Amazon Simple Email Service (SES) API v2.

  Use it instead of `Swoosh.Adapters.AmazonSES` for features that are only in the v2 API,
  such as [subscription management](https://docs.aws.amazon.com/ses/latest/dg/sending-email-subscription-management.html).

  Like `Swoosh.Adapters.AmazonSES`, it sends the email as a raw MIME message, so the
  `:gen_smtp` dependency is required to generate that message.

  Ensure you have the dependency added in your mix.exs file:

      def deps do
        [
          {:swoosh, "~> 1.0"},
          {:gen_smtp, "~> 1.0"}
        ]
      end

  **Note**: If Swoosh was compiled prior to `:gen_smtp` being installed, it may be necessary to
  force a recompilation of the library. This can be accomplished using `mix deps.compile swoosh --force`.

  **This adapter requires an API Client.** Swoosh comes with Hackney, Finch and Req out of the box.
  See the [installation section](https://hexdocs.pm/swoosh/Swoosh.html#module-installation)
  for details.

  ## Configuration options

  ### Required

  * `:region` - the AWS region
  * `:access_key` - the IAM access key
  * `:secret` - the IAM secret

  Allow both `ses:SendEmail` and `ses:SendRawEmail` in the IAM policy. AWS
  [lists both actions](https://docs.aws.amazon.com/service-authorization/latest/reference/list_amazonsimpleemailservicev2.html)
  for this operation.

  ### Optional

  * `:base_url` - the URL to use as the API endpoint, defaults to `https://email.<region>.amazonaws.com`

  The following [request parameters](https://docs.aws.amazon.com/ses/latest/APIReference-V2/API_SendEmail.html#API_SendEmail_RequestBody) can be set in the configuration:

  * `:ses_from_email_address` - mapped to `FromEmailAddress` parameter in the API request
  * `:ses_from_email_address_identity_arn` - mapped to `FromEmailAddressIdentityArn` parameter in the API request
  * `:ses_feedback_forwarding_email_address` - mapped to `FeedbackForwardingEmailAddress` parameter in the API request
  * `:ses_feedback_forwarding_email_address_identity_arn` - mapped to `FeedbackForwardingEmailAddressIdentityArn`
    parameter in the API request

  ## Examples

      # config/config.exs
      config :sample, Sample.Mailer,
        adapter: Swoosh.Adapters.AmazonSESV2,
        region: "region-endpoint",
        access_key: "aws-access-key",
        secret: "aws-secret-key"

      # lib/sample/mailer.ex
      defmodule Sample.Mailer do
        use Swoosh.Mailer, otp_app: :sample
      end

  ## Using with provider options

      import Swoosh.Email

      new()
      |> from("guybrush.threepwood@pirates.grog")
      |> to("elaine.marley@triisland.gov")
      |> subject("Mighty Pirate Newsletter")
      |> text_body("Hello. Unsubscribe: {{amazonSESUnsubscribeUrl}}")
      |> put_provider_option(:tags, [%{name: "name1", value: "test1"}])
      |> put_provider_option(:configuration_set_name, "configuration_set_name1")
      |> put_provider_option(:list_management_options, %{
        contact_list_name: "pirates",
        topic_name: "newsletter"
      })

  ## Provider Options

    * `:tags` (list[map]) - a list of key/value pairs of a tag
    * `:configuration_set_name` (string) - the name of the configuration set
    * `:list_management_options` (map) - the `:contact_list_name` and, optionally, the
      `:topic_name` the email belongs to. SES adds the unsubscribe headers and replaces
      `{{amazonSESUnsubscribeUrl}}` only if the email has a single recipient
    * `:tenant_name` (string) - the name of the tenant to send the email through
    * `:security_token` (string) - temporary security token obtained through
      AWS Security Token Service (AWS STS)

  ## Delivery results

  An accepted email returns `{:ok, %{id: message_id}}`.

  An SES error returns `{:error, {status, %{code: code, message: message}}}`, for example
  `{:error, {400, %{code: "MessageRejected", message: "Email address is not verified."}}}`.
  An error response that is not from SES returns `{:error, {status, body}}`.

  If a 200 response has no message id, the adapter returns
  `{:error, {:acceptance_unknown, 200, body}}`. SES may have sent the email.
  """

  use Swoosh.Adapter,
    required_config: [:region, :access_key, :secret],
    required_deps: [gen_smtp: :mimemail]

  import Swoosh.Email.Render

  alias Swoosh.Adapters.AmazonSES
  alias Swoosh.Adapters.SMTP.Helpers, as: SMTPHelper
  alias Swoosh.Email

  @api_endpoint "/v2/email/outbound-emails"

  @config_params [
    ses_from_email_address: "FromEmailAddress",
    ses_from_email_address_identity_arn: "FromEmailAddressIdentityArn",
    ses_feedback_forwarding_email_address: "FeedbackForwardingEmailAddress",
    ses_feedback_forwarding_email_address_identity_arn:
      "FeedbackForwardingEmailAddressIdentityArn"
  ]

  @impl true
  def deliver(%Email{} = email, config \\ []) do
    with {:ok, raw_message} <- SMTPHelper.safe_body(email, Keyword.delete(config, :keep_bcc)) do
      body = raw_message |> prepare_body(email, config) |> Swoosh.json_library().encode!()
      url = base_url(config) <> @api_endpoint
      headers = prepare_headers(url, body, email, config)

      case Swoosh.ApiClient.post(url, headers, body, email) do
        {:ok, 200, _headers, body} -> parse_response(body)
        {:ok, code, headers, body} -> {:error, parse_error_response(code, headers, body)}
        {:error, reason} -> {:error, reason}
      end
    end
  end

  defp base_url(config) do
    base_url = config[:base_url] || "https://email.#{config[:region]}.amazonaws.com"
    String.trim_trailing(base_url, "/")
  end

  # The security token has to be there before signing, to be part of the signature
  defp prepare_headers(url, body, email, config) do
    uri = URI.parse(url)

    %{"Content-Type" => "application/json", "Host" => host(uri)}
    |> prepare_security_token(email)
    |> AmazonSES.sign_headers(uri.path, body, DateTime.utc_now(), config)
    |> Map.to_list()
  end

  defp host(%{scheme: scheme, host: host, port: port}) do
    if port == URI.default_port(scheme), do: host, else: "#{host}:#{port}"
  end

  defp prepare_security_token(headers, %{provider_options: %{security_token: token}})
       when is_binary(token),
       do: Map.put(headers, "X-Amz-Security-Token", token)

  defp prepare_security_token(headers, _email), do: headers

  defp prepare_body(raw_message, email, config) do
    %{"Content" => %{"Raw" => %{"Data" => Base.encode64(raw_message)}}}
    |> prepare_destination(email)
    |> prepare_config_params(config)
    |> prepare_configuration_set_name(email)
    |> prepare_tags(email)
    |> prepare_list_management_options(email)
    |> prepare_tenant_name(email)
  end

  # The raw message has no Bcc header, so SES only learns about these recipients from here
  defp prepare_destination(body, %{to: to, cc: cc, bcc: bcc}) do
    destination =
      for {key, [_ | _] = recipients} <- [ToAddresses: to, CcAddresses: cc, BccAddresses: bcc],
          into: %{} do
        {key, Enum.map(recipients, fn {_name, address} -> render_recipient({nil, address}) end)}
      end

    Map.put(body, "Destination", destination)
  end

  defp prepare_config_params(body, config) do
    for {key, param} <- @config_params, value = config[key], into: body, do: {param, value}
  end

  defp prepare_configuration_set_name(body, %{provider_options: %{configuration_set_name: name}}),
    do: Map.put(body, "ConfigurationSetName", name)

  defp prepare_configuration_set_name(body, _email), do: body

  defp prepare_tags(body, %{provider_options: %{tags: tags}}) do
    tags =
      Enum.map(tags, fn %{name: name, value: value} -> %{"Name" => name, "Value" => value} end)

    Map.put(body, "EmailTags", tags)
  end

  defp prepare_tags(body, _email), do: body

  defp prepare_list_management_options(body, %{
         provider_options: %{list_management_options: options}
       }),
       do: Map.put(body, "ListManagementOptions", list_management_options(options))

  defp prepare_list_management_options(body, _email), do: body

  defp list_management_options(%{contact_list_name: list, topic_name: topic}),
    do: %{"ContactListName" => list, "TopicName" => topic}

  defp list_management_options(%{contact_list_name: list}), do: %{"ContactListName" => list}

  defp prepare_tenant_name(body, %{provider_options: %{tenant_name: name}}),
    do: Map.put(body, "TenantName", name)

  defp prepare_tenant_name(body, _email), do: body

  defp parse_response(body) do
    case Swoosh.json_library().decode(body) do
      {:ok, %{"MessageId" => id}} when is_binary(id) and id != "" -> {:ok, %{id: id}}
      _ -> {:error, {:acceptance_unknown, 200, body}}
    end
  end

  # The name of the exception is only in a header
  defp parse_error_response(status, headers, body) do
    with code when is_binary(code) <- error_code(headers),
         {:ok, %{} = error} <- Swoosh.json_library().decode(body) do
      {status, %{code: code, message: error["message"] || error["Message"]}}
    else
      _ -> {status, body}
    end
  end

  # It can be followed by a URL: "ValidationException:http://internal.amazon.com/coral/..."
  defp error_code(headers) do
    Enum.find_value(headers, fn {name, value} ->
      if String.downcase(name) == "x-amzn-errortype", do: value |> String.split(":") |> hd()
    end)
  end
end
