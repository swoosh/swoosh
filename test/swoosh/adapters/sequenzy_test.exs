defmodule Swoosh.Adapters.SequenzyTest do
  use Swoosh.AdapterCase, async: true

  import Plug.Conn, only: [get_req_header: 2, resp: 3]
  import Swoosh.Email

  alias Swoosh.Adapters.Sequenzy
  alias Swoosh.Attachment
  alias Swoosh.Mailer

  @endpoint "/api/v1/transactional/send"

  setup do
    bypass = Bypass.open()

    config = [
      adapter: Sequenzy,
      api_key: "seq_live_test_key",
      base_url: "http://localhost:#{bypass.port}"
    ]

    email =
      new()
      |> from("sender@example.com")
      |> to("recipient@example.com")
      |> subject("Welcome")
      |> html_body("<h1>Hello</h1>")

    {:ok, bypass: bypass, config: config, email: email}
  end

  test "sends an HTML email with bearer authentication", context do
    Bypass.expect_once(context.bypass, "POST", @endpoint, fn conn ->
      assert get_req_header(conn, "authorization") == ["Bearer seq_live_test_key"]
      assert get_req_header(conn, "content-type") == ["application/json"]

      assert parse(conn).body_params == %{
               "from" => "sender@example.com",
               "to" => ["recipient@example.com"],
               "subject" => "Welcome",
               "body" => "<h1>Hello</h1>"
             }

      respond(conn, 200, %{"success" => true, "emailSendId" => "send_123"})
    end)

    assert Mailer.deliver(context.email, context.config) == {:ok, %{id: "send_123"}}
  end

  test "escapes plain text fallback when html_body is omitted", context do
    email =
      new()
      |> from("sender@example.com")
      |> to("recipient@example.com")
      |> subject("Plain")
      |> text_body("Hello <world> & \"team\"")

    Bypass.expect_once(context.bypass, "POST", @endpoint, fn conn ->
      assert parse(conn).body_params["body"] ==
               "<pre>Hello &lt;world&gt; &amp; &quot;team&quot;</pre>"

      respond(conn, 200, %{"success" => true, "emailSendId" => "send_text"})
    end)

    assert Mailer.deliver(email, context.config) == {:ok, %{id: "send_text"}}
  end

  test "sends named recipients, cc, bcc, replyTo, headers, and provider options", context do
    email =
      context.email
      |> from({"Support", "sender@example.com"})
      |> to({"Jane Doe", "jane@example.com"})
      |> cc({"Team", "team@example.com"})
      |> bcc("archive@example.com")
      |> reply_to({"Replies", "replies@example.com"})
      |> header("X-Ticket", "123")
      |> put_provider_option(:track_as, "welcome")
      |> put_provider_option(:preview, "Welcome aboard")
      |> put_provider_option(:variables, %{"plan" => "pro"})
      |> put_provider_option(:tracking_settings, %{open_tracking: false, click_tracking: false})
      |> put_provider_option(:idempotency_key, "idem_123")

    Bypass.expect_once(context.bypass, "POST", @endpoint, fn conn ->
      assert get_req_header(conn, "idempotency-key") == ["idem_123"]

      assert parse(conn).body_params == %{
               "from" => "Support <sender@example.com>",
               "to" => ["Jane Doe <jane@example.com>", "recipient@example.com"],
               "cc" => ["Team <team@example.com>"],
               "bcc" => ["archive@example.com"],
               "replyTo" => "Replies <replies@example.com>",
               "subject" => "Welcome",
               "body" => "<h1>Hello</h1>",
               "headers" => %{"X-Ticket" => "123"},
               "trackAs" => "welcome",
               "preview" => "Welcome aboard",
               "variables" => %{"plan" => "pro"},
               "trackingSettings" => %{"openTracking" => false, "clickTracking" => false}
             }

      respond(conn, 200, %{"success" => true, "emailSendId" => "send_456"})
    end)

    assert Mailer.deliver(email, context.config) == {:ok, %{id: "send_456"}}
  end

  test "reads tracking settings from string keys, camelCase keys and keyword lists", context do
    for settings <- [
          %{"open_tracking" => false, "clickTracking" => false},
          %{openTracking: false, click_tracking: false},
          [open_tracking: false, click_tracking: false]
        ] do
      Bypass.expect_once(context.bypass, "POST", @endpoint, fn conn ->
        assert parse(conn).body_params["trackingSettings"] ==
                 %{"openTracking" => false, "clickTracking" => false}

        respond(conn, 200, %{"success" => true, "emailSendId" => "send_789"})
      end)

      email = put_provider_option(context.email, :tracking_settings, settings)

      assert Mailer.deliver(email, context.config) == {:ok, %{id: "send_789"}}
    end
  end

  test "returns error for tracking settings it cannot read", context do
    for settings <- ["off", [:open_tracking], 1] do
      email = put_provider_option(context.email, :tracking_settings, settings)

      assert Sequenzy.deliver(email, context.config) == {:error, :invalid_tracking_settings}
    end
  end

  test "encodes regular and inline attachments", context do
    email =
      context.email
      |> attachment(Attachment.new({:data, "hello"}, filename: "hello.txt"))
      |> attachment(
        Attachment.new({:data, <<0, 255>>},
          filename: "logo.png",
          content_type: "image/png",
          type: :inline,
          cid: "logo"
        )
      )

    Bypass.expect_once(context.bypass, "POST", @endpoint, fn conn ->
      assert parse(conn).body_params["attachments"] == [
               %{
                 "filename" => "logo.png",
                 "content" => "AP8=",
                 "contentType" => "image/png",
                 "contentId" => "logo"
               },
               %{
                 "filename" => "hello.txt",
                 "content" => "aGVsbG8=",
                 "contentType" => "text/plain"
               }
             ]

      respond(conn, 200, %{"success" => true, "emailSendId" => "send_att"})
    end)

    assert Mailer.deliver(email, context.config) == {:ok, %{id: "send_att"}}
  end

  test "returns error for multiple reply-to addresses", context do
    email =
      context.email
      |> reply_to([{"One", "one@example.com"}, {"Two", "two@example.com"}])

    assert Mailer.deliver(email, context.config) == {:error, :multiple_reply_to_not_supported}
  end

  test "returns error for attachment without filename", context do
    email =
      context.email
      |> attachment(Attachment.new({:data, "hello"}, filename: ""))

    assert Mailer.deliver(email, context.config) == {:error, :attachment_filename_required}
  end

  test "returns error on non-2xx API failure", context do
    Bypass.expect_once(context.bypass, "POST", @endpoint, fn conn ->
      respond(conn, 422, %{"error" => "Invalid recipient"})
    end)

    assert Mailer.deliver(context.email, context.config) ==
             {:error, {422, %{"error" => "Invalid recipient"}}}
  end

  test "returns acceptance_unknown on 2xx response without explicit success", context do
    Bypass.expect_once(context.bypass, "POST", @endpoint, fn conn ->
      respond(conn, 200, %{"ok" => true})
    end)

    assert Mailer.deliver(context.email, context.config) ==
             {:error, {:acceptance_unknown, 200, %{"ok" => true}}}
  end

  test "validate_config rejects missing or whitespace api_key" do
    assert :ok == Sequenzy.validate_config(api_key: "seq_live_abc")

    assert_raise ArgumentError, fn ->
      Sequenzy.validate_config([])
    end

    assert_raise ArgumentError, fn ->
      Sequenzy.validate_config(api_key: "bad key\n")
    end
  end

  defp respond(conn, status, body) do
    conn
    |> Plug.Conn.put_resp_content_type("application/json")
    |> resp(status, Swoosh.json_library().encode!(body))
  end
end
