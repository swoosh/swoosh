defmodule Swoosh.Integration.Adapters.SendgridTest do
  use ExUnit.Case, async: true

  import Swoosh.Email

  @moduletag integration: true

  setup_all do
    config = [
      api_key: System.get_env("SENDGRID_API_KEY"),
      domain: System.get_env("SENDGRID_DOMAIN")
    ]

    {:ok, config: config}
  end

  test "simple deliver", %{config: config} do
    email =
      new()
      |> from({"Swoosh Sendgrid", "swoosh+sendgrid@#{config[:domain]}"})
      |> reply_to("swoosh+replyto@#{config[:domain]}")
      |> to("swoosh+to@#{config[:domain]}")
      |> cc("swoosh+cc@#{config[:domain]}")
      |> bcc("swoosh+bcc@#{config[:domain]}")
      |> subject("Swoosh - Sendgrid integration test")
      |> text_body("This email was sent by the Swoosh library automation testing")
      |> html_body("<p>This email was sent by the Swoosh library automation testing</p>")

    assert {:ok, _response} = Swoosh.Adapters.Sendgrid.deliver(email, config)
  end

  # A provider accepts an email whose inline image points at nothing, so this
  # reads the received copy back from a testmail.app inbox
  @tag skip: !(System.get_env("TESTMAIL_API_KEY") && System.get_env("TESTMAIL_NAMESPACE"))
  test "inline attachment arrives with its cid", %{config: config} do
    namespace = System.get_env("TESTMAIL_NAMESPACE")
    tag = Base.encode16(:crypto.strong_rand_bytes(8), case: :lower)

    email =
      new()
      |> from({"Swoosh Sendgrid", "swoosh+sendgrid@#{config[:domain]}"})
      |> to("#{namespace}.#{tag}@inbox.testmail.app")
      |> subject("Swoosh - Sendgrid inline attachment integration test")
      |> html_body(~s(<p>Sent by the Swoosh library automation testing <img src="cid:logo"></p>))
      |> attachment(
        Swoosh.Attachment.new({:data, "image-data"},
          filename: "logo.png",
          content_type: "image/png",
          type: :inline,
          cid: "logo"
        )
      )

    assert {:ok, _response} = Swoosh.Adapters.Sendgrid.deliver(email, config)

    # The live query answers once the email arrives, or redirects after 60 seconds
    assert {:ok, %{status: 200, body: %{"emails" => [received]}}} =
             Req.get("https://api.testmail.app/api/json",
               params: [
                 apikey: System.get_env("TESTMAIL_API_KEY"),
                 namespace: namespace,
                 tag: tag,
                 livequery: true
               ],
               receive_timeout: 90_000,
               redirect: false,
               retry: false
             )

    assert [%{"filename" => "logo.png", "cid" => "logo"}] = received["attachments"]
  end
end
