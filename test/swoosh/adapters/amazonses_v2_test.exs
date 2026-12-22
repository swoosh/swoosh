defmodule Swoosh.Adapters.AmazonSESV2Test do
  use Swoosh.AdapterCase, async: true

  import Swoosh.Email
  alias Swoosh.Adapters.AmazonSES
  alias Swoosh.Adapters.AmazonSESV2

  @path "/v2/email/outbound-emails"
  @success_response ~s({"MessageId": "messageId"})

  setup do
    bypass = Bypass.open()

    config = [
      region: "us-east-1",
      access_key: "test_access",
      secret: "test_secret",
      base_url: "http://localhost:#{bypass.port}"
    ]

    # The Date and Message-ID headers make the raw message reproducible
    valid_email =
      new()
      |> from("guybrush.threepwood@pirates.grog")
      |> to("elaine.marley@triisland.gov")
      |> subject("Mighty Pirate Newsletter")
      |> header("Date", "Thu, 26 Nov 2026 12:00:00 +0000")
      |> header("Message-ID", "<fixed@pirates.grog>")
      |> text_body("Hello")

    {:ok, bypass: bypass, config: config, valid_email: valid_email}
  end

  # Delivers the email and returns the request as {conn, raw request body}
  defp deliver(bypass, email, config, path \\ @path) do
    test_pid = self()

    Bypass.expect_once(bypass, "POST", path, fn conn ->
      {:ok, body, conn} = Plug.Conn.read_body(conn)
      send(test_pid, {:request, conn, body})
      Plug.Conn.resp(conn, 200, @success_response)
    end)

    assert AmazonSESV2.deliver(email, config) == {:ok, %{id: "messageId"}}
    assert_received {:request, conn, body}
    {conn, body}
  end

  defp deliver_params(bypass, email, config) do
    {_conn, body} = deliver(bypass, email, config)
    Swoosh.json_library().decode!(body)
  end

  defp raw_message(params), do: Base.decode64!(params["Content"]["Raw"]["Data"])

  # Without converting the charset, which needs the optional :iconv
  defp decode_mime(raw_message), do: :mimemail.decode(raw_message, encoding: :none)

  defp req_header(conn, name), do: conn |> Plug.Conn.get_req_header(name) |> List.first()

  test "a sent email results in :ok", %{bypass: bypass, config: config, valid_email: email} do
    params = deliver_params(bypass, email, config)

    assert params == %{
             "Content" => %{"Raw" => %{"Data" => params["Content"]["Raw"]["Data"]}},
             "Destination" => %{"ToAddresses" => ["elaine.marley@triisland.gov"]}
           }

    assert raw_message(params) == Swoosh.Adapters.SMTP.Helpers.body(email, [])
  end

  test "deliver/1 with all recipients keeps bcc out of the message",
       %{bypass: bypass, config: config, valid_email: valid_email} do
    email =
      valid_email
      |> put_to([{"Murry The Skull", "murry@lechucksship.gov"}, "elaine.marley@triisland.gov"])
      |> cc({"Cannibals", "canni723@monkeyisland.com"})
      |> bcc([{"LeChuck", "lechuck@underworld.com"}, "stan@coolshirt.com"])
      |> reply_to("reply@pirates.grog")

    params = deliver_params(bypass, email, config)

    assert params["Destination"] == %{
             "ToAddresses" => ["murry@lechucksship.gov", "elaine.marley@triisland.gov"],
             "CcAddresses" => ["canni723@monkeyisland.com"],
             "BccAddresses" => ["lechuck@underworld.com", "stan@coolshirt.com"]
           }

    raw_message = raw_message(params)

    assert raw_message =~
             "To: Murry The Skull <murry@lechucksship.gov>, elaine.marley@triisland.gov\r\n"

    assert raw_message =~ "Cc: Cannibals <canni723@monkeyisland.com>\r\n"
    assert raw_message =~ "Reply-To: reply@pirates.grog\r\n"

    for hidden <- ["bcc", "lechuck@underworld.com", "stan@coolshirt.com"] do
      refute String.downcase(raw_message) =~ hidden
    end
  end

  test "deliver/1 keeps bcc out of the message when the config has :keep_bcc",
       %{bypass: bypass, config: config, valid_email: valid_email} do
    email = bcc(valid_email, "stan@coolshirt.com")
    params = deliver_params(bypass, email, [{:keep_bcc, true} | config])

    assert params["Destination"]["BccAddresses"] == ["stan@coolshirt.com"]
    refute raw_message(params) =~ "stan@coolshirt.com"
  end

  test "deliver/1 with only bcc recipients",
       %{bypass: bypass, config: config, valid_email: valid_email} do
    email = valid_email |> put_to([]) |> bcc("stan@coolshirt.com")

    assert deliver_params(bypass, email, config)["Destination"] == %{
             "BccAddresses" => ["stan@coolshirt.com"]
           }
  end

  test "deliver/1 with non-ASCII content", %{bypass: bypass, config: config} do
    email =
      new()
      |> from({"Gÿbrush", "guybrush.threepwood@pirates.grog"})
      |> to({"Élaine", "elaine.marley@trïisland.gov"})
      |> subject("Grüße aus Mêlée")
      |> text_body("Ahoy ☠")
      |> html_body("<p>Ahoy ☠</p>")

    params = deliver_params(bypass, email, config)
    raw_message = raw_message(params)

    assert params["Destination"] == %{"ToAddresses" => ["elaine.marley@xn--trisland-v2a.gov"]}
    assert for(<<char <- raw_message>>, char > 127, do: char) == []
    assert raw_message =~ "Subject: =?UTF-8?Q?Gr=C3=BC=C3=9Fe_aus_M=C3=AAl=C3=A9e?=\r\n"

    assert {"multipart", "alternative", _, _, [text, html]} = decode_mime(raw_message)
    assert {"text", "plain", _, _, "Ahoy ☠"} = text
    assert {"text", "html", _, _, "<p>Ahoy ☠</p>"} = html
  end

  test "deliver/1 with provider options",
       %{bypass: bypass, config: config, valid_email: valid_email} do
    email =
      valid_email
      |> put_provider_option(:tags, [
        %{name: "name1", value: "test1"},
        %{name: "name2", value: "test2"}
      ])
      |> put_provider_option(:configuration_set_name, "configuration_set_name1")
      |> put_provider_option(:list_management_options, %{
        contact_list_name: "pirates",
        topic_name: "newsletter"
      })
      |> put_provider_option(:tenant_name, "tenant1")

    params = deliver_params(bypass, email, config)

    assert Map.drop(params, ["Content", "Destination"]) == %{
             "EmailTags" => [
               %{"Name" => "name1", "Value" => "test1"},
               %{"Name" => "name2", "Value" => "test2"}
             ],
             "ConfigurationSetName" => "configuration_set_name1",
             "ListManagementOptions" => %{
               "ContactListName" => "pirates",
               "TopicName" => "newsletter"
             },
             "TenantName" => "tenant1"
           }
  end

  test "deliver/1 with a contact list and no topic",
       %{bypass: bypass, config: config, valid_email: valid_email} do
    email =
      put_provider_option(valid_email, :list_management_options, %{contact_list_name: "pirates"})

    assert deliver_params(bypass, email, config)["ListManagementOptions"] == %{
             "ContactListName" => "pirates"
           }
  end

  test "optional config params are sent when they're set in the config",
       %{bypass: bypass, config: config, valid_email: email} do
    config =
      config ++
        [
          ses_from_email_address: "from@example.com",
          ses_from_email_address_identity_arn: "arn:aws:ses:us-east-1:123:identity/example.com",
          ses_feedback_forwarding_email_address: "bounce@example.org",
          ses_feedback_forwarding_email_address_identity_arn:
            "arn:aws:ses:us-east-1:123:identity/example.org"
        ]

    params = deliver_params(bypass, email, config)

    assert Map.drop(params, ["Content", "Destination"]) == %{
             "FromEmailAddress" => "from@example.com",
             "FromEmailAddressIdentityArn" => "arn:aws:ses:us-east-1:123:identity/example.com",
             "FeedbackForwardingEmailAddress" => "bounce@example.org",
             "FeedbackForwardingEmailAddressIdentityArn" =>
               "arn:aws:ses:us-east-1:123:identity/example.org"
           }
  end

  # The expected signatures were computed with botocore 1.45.6, the AWS SDK for Python:
  # `SigV4Auth(Credentials("test_access", "test_secret", token), "ses", "us-east-1")`
  test "signs a request like the AWS SDK", %{config: config} do
    body = ~s({"Subject":"Grüße, café"})
    date_time = ~U[2015-08-30 12:36:00Z]
    headers = %{"Content-Type" => "application/json"}

    credential = "AWS4-HMAC-SHA256 Credential=test_access/20150830/us-east-1/ses/aws4_request"

    assert AmazonSES.sign_headers(headers, @path, body, date_time, config) == %{
             "Content-Length" => "28",
             "Content-Type" => "application/json",
             "Host" => "email.us-east-1.amazonaws.com",
             "X-Amz-Date" => "20150830T123600Z",
             "Authorization" =>
               "#{credential}, SignedHeaders=content-length;content-type;host;x-amz-date, " <>
                 "Signature=debcc4af259fe54ff0839b9dfab5398988a481bc12ebcc138f3f811b2e780409"
           }

    headers = Map.put(headers, "X-Amz-Security-Token", "test_token")

    assert AmazonSES.sign_headers(headers, @path, body, date_time, config)["Authorization"] ==
             "#{credential}, " <>
               "SignedHeaders=content-length;content-type;host;x-amz-date;x-amz-security-token, " <>
               "Signature=a3de62e4c397fe3326507608d598f7d5b913bafbb1d2f9bdb289047fbf5fcbba"
  end

  test "signs the request that is sent, with the host and path of the URL",
       %{bypass: bypass, config: config, valid_email: valid_email} do
    config = Keyword.update!(config, :base_url, &(&1 <> "/proxy/"))

    email =
      valid_email
      |> put_provider_option(:security_token, "test_token")
      # makes the number of characters differ from the number of bytes
      |> put_provider_option(:configuration_set_name, "café")

    {conn, body} = deliver(bypass, email, config, "/proxy" <> @path)

    assert conn.request_path == "/proxy" <> @path
    assert req_header(conn, "content-type") == "application/json"
    assert req_header(conn, "content-length") == to_string(byte_size(body))
    assert req_header(conn, "host") == "localhost:#{bypass.port}"
    assert req_header(conn, "x-amz-security-token") == "test_token"

    {:ok, date_time, 0} = conn |> req_header("x-amz-date") |> DateTime.from_iso8601(:basic)
    assert abs(DateTime.diff(DateTime.utc_now(), date_time)) < 60

    signed =
      AmazonSES.sign_headers(
        %{
          "Content-Type" => "application/json",
          "Host" => "localhost:#{bypass.port}",
          "X-Amz-Security-Token" => "test_token"
        },
        conn.request_path,
        body,
        date_time,
        config
      )

    assert req_header(conn, "authorization") == signed["Authorization"]
  end

  # ExAws credentials have a nil token when it isn't set in the environment
  test "deliver/1 without a security token",
       %{bypass: bypass, config: config, valid_email: valid_email} do
    email = put_provider_option(valid_email, :security_token, nil)
    {conn, _body} = deliver(bypass, email, config)

    assert req_header(conn, "x-amz-security-token") == nil
    refute req_header(conn, "authorization") =~ "x-amz-security-token"
  end

  test "deliver/2 returns an error for a malformed address instead of raising",
       %{config: config, valid_email: valid_email} do
    # No Bypass expectation: any request to the API fails the test.
    assert {:error, {:smtp_rfc5322_parse, _}} =
             valid_email |> put_to("[foo]@bar.com") |> AmazonSESV2.deliver(config)

    assert {:error, {:invalid_address, _}} =
             valid_email |> bcc("stan@coolshirt.com\r\n") |> AmazonSESV2.deliver(config)
  end

  test "deliver/1 with an SES error returns the status, code and message",
       %{bypass: bypass, config: config, valid_email: email} do
    for {type, body} <- [
          {"MessageRejected", ~s({"message": "Email address is not verified."})},
          {"MessageRejected:http://internal.amazon.com/coral/com.amazonaws.ses/",
           ~s({"Message": "Email address is not verified."})}
        ] do
      Bypass.expect_once(bypass, "POST", @path, fn conn ->
        # put_resp_header/3 only takes lower-case names, SES sends this one
        conn
        |> Map.update!(:resp_headers, &[{"x-amzn-ErrorType", type} | &1])
        |> Plug.Conn.resp(400, body)
      end)

      assert AmazonSESV2.deliver(email, config) ==
               {:error,
                {400, %{code: "MessageRejected", message: "Email address is not verified."}}}
    end
  end

  test "deliver/1 with an error that is not from SES returns the status and body",
       %{bypass: bypass, config: config, valid_email: email} do
    Bypass.expect_once(bypass, "POST", @path, &Plug.Conn.resp(&1, 502, "<h1>Bad Gateway</h1>"))

    assert AmazonSESV2.deliver(email, config) == {:error, {502, "<h1>Bad Gateway</h1>"}}
  end

  test "deliver/1 with a non-JSON SES error returns the status and body",
       %{bypass: bypass, config: config, valid_email: email} do
    Bypass.expect_once(bypass, "POST", @path, fn conn ->
      conn
      |> Plug.Conn.put_resp_header("x-amzn-errortype", "ServiceUnavailable")
      |> Plug.Conn.resp(503, "unavailable")
    end)

    assert AmazonSESV2.deliver(email, config) == {:error, {503, "unavailable"}}
  end

  test "deliver/1 with an unreadable success response",
       %{bypass: bypass, config: config, valid_email: email} do
    for body <- ["", "{}", ~s({"MessageId": null}), ~s({"MessageId": ""})] do
      Bypass.expect_once(bypass, "POST", @path, &Plug.Conn.resp(&1, 200, body))

      assert AmazonSESV2.deliver(email, config) == {:error, {:acceptance_unknown, 200, body}}
    end
  end

  test "deliver/1 with a connection error", %{bypass: bypass, config: config, valid_email: email} do
    Bypass.down(bypass)

    assert {:error, _reason} = AmazonSESV2.deliver(email, config)
  end

  test "validate_config/1 with valid config", %{config: config} do
    assert AmazonSESV2.validate_config(config) == :ok
  end

  test "validate_config/1 with invalid config" do
    assert_raise ArgumentError,
                 """
                 expected [:secret, :access_key, :region] to be set, got: []
                 """,
                 fn ->
                   AmazonSESV2.validate_config([])
                 end
  end
end

defmodule Swoosh.Adapters.AmazonSESV2EndpointTest do
  use ExUnit.Case, async: false

  import Swoosh.Email

  defmodule Client do
    @behaviour Swoosh.ApiClient

    @impl true
    def post(url, headers, _body, _email) do
      send(self(), {:request, url, Map.new(headers)["Host"]})
      {:error, :test_transport_failure}
    end
  end

  setup do
    previous_client = Application.fetch_env!(:swoosh, :api_client)
    Application.put_env(:swoosh, :api_client, Client)
    on_exit(fn -> Application.put_env(:swoosh, :api_client, previous_client) end)
  end

  test "uses the endpoint of the region by default" do
    email =
      new()
      |> from("guybrush.threepwood@pirates.grog")
      |> to("elaine.marley@triisland.gov")
      |> text_body("Hello")

    config = [region: "eu-west-1", access_key: "test_access", secret: "test_secret"]

    assert Swoosh.Adapters.AmazonSESV2.deliver(email, config) == {:error, :test_transport_failure}

    assert_received {:request, "https://email.eu-west-1.amazonaws.com/v2/email/outbound-emails",
                     "email.eu-west-1.amazonaws.com"}
  end
end
