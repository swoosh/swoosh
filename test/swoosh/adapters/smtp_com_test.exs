defmodule Swoosh.Adapters.SMTPComTest do
  use Swoosh.AdapterCase, async: true

  import Plug.Conn, only: [get_req_header: 2, resp: 3]
  import Swoosh.Email

  alias Swoosh.Adapters.SMTPCom
  alias Swoosh.Attachment

  @success_response ~s({"status": "success", "data": {"message": "accepted, msg_id: msg-123"}})

  setup do
    bypass = Bypass.open()

    config = [
      base_url: "http://localhost:#{bypass.port}",
      api_key: "test-api-key",
      channel: "test-channel"
    ]

    valid_email =
      new()
      |> from({"Sender", "sender@example.com"})
      |> to({"Recipient", "recipient@example.com"})
      |> subject("Hello, World!")
      |> html_body("<h1>Hello</h1>")

    {:ok, bypass: bypass, config: config, valid_email: valid_email}
  end

  test "a sent email results in :ok", %{bypass: bypass, config: config, valid_email: email} do
    Bypass.expect_once(bypass, "POST", "/messages", fn conn ->
      assert get_req_header(conn, "authorization") == ["Bearer test-api-key"]
      assert get_req_header(conn, "content-type") == ["application/json"]
      assert get_req_header(conn, "accept") == ["application/json"]

      assert parse(conn).body_params == %{
               "channel" => "test-channel",
               "subject" => "Hello, World!",
               "originator" => %{
                 "from" => %{"name" => "Sender", "address" => "sender@example.com"}
               },
               "recipients" => %{
                 "to" => [%{"name" => "Recipient", "address" => "recipient@example.com"}]
               },
               "body" => %{
                 "parts" => [
                   %{"type" => "text/html", "charset" => "UTF-8", "content" => "<h1>Hello</h1>"}
                 ]
               }
             }

      resp(conn, 200, @success_response)
    end)

    assert SMTPCom.deliver(email, config) == {:ok, %{id: "msg-123"}}
  end

  test "delivery through Swoosh.Mailer", %{bypass: bypass, config: config, valid_email: email} do
    Bypass.expect_once(bypass, "POST", "/messages", fn conn ->
      resp(conn, 200, @success_response)
    end)

    assert Swoosh.Mailer.deliver(email, [adapter: SMTPCom] ++ config) == {:ok, %{id: "msg-123"}}
  end

  test "deliver/1 with all fields returns :ok", %{bypass: bypass, config: config} do
    email =
      new()
      |> from("sender@example.com")
      |> to([{"User One", "one@example.com"}, "two@example.com"])
      |> cc({"CC User", "cc@example.com"})
      |> bcc("bcc@example.com")
      |> reply_to({"Reply", "reply@example.com"})
      |> subject("All fields")
      |> text_body("Hello")
      |> html_body("<h1>Hello</h1>")
      |> header("X-Custom", "custom-value")

    Bypass.expect_once(bypass, "POST", "/messages", fn conn ->
      assert parse(conn).body_params == %{
               "channel" => "test-channel",
               "subject" => "All fields",
               "originator" => %{
                 "from" => %{"address" => "sender@example.com"},
                 "reply_to" => %{"name" => "Reply", "address" => "reply@example.com"}
               },
               "recipients" => %{
                 "to" => [
                   %{"name" => "User One", "address" => "one@example.com"},
                   %{"address" => "two@example.com"}
                 ],
                 "cc" => [%{"name" => "CC User", "address" => "cc@example.com"}],
                 "bcc" => [%{"address" => "bcc@example.com"}]
               },
               "body" => %{
                 "parts" => [
                   %{"type" => "text/plain", "charset" => "UTF-8", "content" => "Hello"},
                   %{"type" => "text/html", "charset" => "UTF-8", "content" => "<h1>Hello</h1>"}
                 ]
               },
               "custom_headers" => %{"X-Custom" => "custom-value"}
             }

      resp(conn, 200, @success_response)
    end)

    assert SMTPCom.deliver(email, config) == {:ok, %{id: "msg-123"}}
  end

  test "deliver/1 with a single reply-to in a list", %{bypass: bypass, config: config} do
    email =
      new()
      |> from("sender@example.com")
      |> to("recipient@example.com")
      |> reply_to(["reply@example.com"])
      |> text_body("Hello")

    Bypass.expect_once(bypass, "POST", "/messages", fn conn ->
      assert parse(conn).body_params["originator"]["reply_to"] == %{
               "address" => "reply@example.com"
             }

      resp(conn, 200, @success_response)
    end)

    assert {:ok, _} = SMTPCom.deliver(email, config)
  end

  test "deliver/1 with multiple reply-to addresses returns an error", %{config: config} do
    email =
      new()
      |> from("sender@example.com")
      |> to("recipient@example.com")
      |> reply_to(["one@example.com", "two@example.com"])

    assert SMTPCom.deliver(email, config) == {:error, :multiple_reply_to_not_supported}
  end

  test "deliver/1 with attachments", %{bypass: bypass, config: config, valid_email: email} do
    email =
      email
      |> attachment(
        Attachment.new({:data, "file content"},
          filename: "report.txt",
          content_type: "text/plain"
        )
      )
      |> attachment(
        Attachment.new({:data, "image data"},
          filename: "logo.png",
          content_type: "image/png",
          type: :inline,
          cid: "logo"
        )
      )

    # Swoosh.Email.attachment/2 prepends, so the last added attachment comes first
    Bypass.expect_once(bypass, "POST", "/messages", fn conn ->
      assert parse(conn).body_params["body"]["attachments"] == [
               %{
                 "type" => "image/png",
                 "filename" => "logo.png",
                 "encoding" => "base64",
                 "content" => Base.encode64("image data"),
                 "disposition" => "inline",
                 "cid" => "logo"
               },
               %{
                 "type" => "text/plain",
                 "filename" => "report.txt",
                 "encoding" => "base64",
                 "content" => Base.encode64("file content"),
                 "disposition" => "attachment"
               }
             ]

      resp(conn, 200, @success_response)
    end)

    assert {:ok, %{id: "msg-123"}} = SMTPCom.deliver(email, config)
  end

  test "deliver/1 infers a missing attachment content type from the filename", %{
    bypass: bypass,
    config: config,
    valid_email: email
  } do
    email =
      email
      |> attachment(Attachment.new({:data, "file content"}, filename: "report.txt"))
      |> attachment(Attachment.new({:data, "image data"}, filename: "logo.png"))
      |> attachment(Attachment.new({:data, "unknown"}, filename: "blob"))

    Bypass.expect_once(bypass, "POST", "/messages", fn conn ->
      types = Enum.map(parse(conn).body_params["body"]["attachments"], & &1["type"])
      assert types == ["application/octet-stream", "image/png", "text/plain"]

      resp(conn, 200, @success_response)
    end)

    assert {:ok, %{id: "msg-123"}} = SMTPCom.deliver(email, config)
  end

  test "deliver/1 with an attachment that has no filename or content type", %{
    bypass: bypass,
    config: config,
    valid_email: email
  } do
    email = attachment(email, Attachment.new({:data, "file content"}))

    Bypass.expect_once(bypass, "POST", "/messages", fn conn ->
      assert [%{"type" => "application/octet-stream"}] =
               parse(conn).body_params["body"]["attachments"]

      resp(conn, 200, @success_response)
    end)

    assert {:ok, %{id: "msg-123"}} = SMTPCom.deliver(email, config)
  end

  test "deliver/1 reads the message id from a msg_id field", %{
    bypass: bypass,
    config: config,
    valid_email: email
  } do
    Bypass.expect_once(bypass, "POST", "/messages", fn conn ->
      resp(conn, 200, ~s({"status": "success", "data": {"msg_id": "msg-456"}}))
    end)

    assert SMTPCom.deliver(email, config) == {:ok, %{id: "msg-456"}}
  end

  test "deliver/1 with a message that has no message id", %{
    bypass: bypass,
    config: config,
    valid_email: email
  } do
    Bypass.expect_once(bypass, "POST", "/messages", fn conn ->
      resp(conn, 200, ~s({"status": "success", "data": {"message": "accepted"}}))
    end)

    assert SMTPCom.deliver(email, config) == {:ok, %{}}
  end

  test "deliver/1 without a message id in the response", %{
    bypass: bypass,
    config: config,
    valid_email: email
  } do
    Bypass.expect_once(bypass, "POST", "/messages", fn conn ->
      resp(conn, 200, ~s({"status": "success", "data": {}}))
    end)

    assert SMTPCom.deliver(email, config) == {:ok, %{}}
  end

  test "deliver/1 with 4xx response", %{bypass: bypass, config: config, valid_email: email} do
    error = ~s({"status": "fail", "data": {"channel": "invalid"}})

    Bypass.expect_once(bypass, "POST", "/messages", fn conn ->
      resp(conn, 400, error)
    end)

    assert SMTPCom.deliver(email, config) ==
             {:error, {400, %{"status" => "fail", "data" => %{"channel" => "invalid"}}}}
  end

  test "deliver/1 with 5xx non-JSON response", %{
    bypass: bypass,
    config: config,
    valid_email: email
  } do
    Bypass.expect_once(bypass, "POST", "/messages", fn conn ->
      resp(conn, 502, "Bad Gateway")
    end)

    assert SMTPCom.deliver(email, config) == {:error, {502, "Bad Gateway"}}
  end

  test "deliver/1 with connection error", %{bypass: bypass, config: config, valid_email: email} do
    Bypass.down(bypass)

    assert {:error, _} = SMTPCom.deliver(email, config)
  end

  test "validate_config/1 with valid config", %{config: config} do
    assert SMTPCom.validate_config(config) == :ok
  end

  test "validate_config/1 with invalid config" do
    assert_raise ArgumentError,
                 """
                 expected [:channel, :api_key] to be set, got: []
                 """,
                 fn -> SMTPCom.validate_config([]) end
  end
end
