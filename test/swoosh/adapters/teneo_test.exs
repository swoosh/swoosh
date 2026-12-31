defmodule Swoosh.Adapters.TeneoTest do
  use Swoosh.AdapterCase, async: true

  import Swoosh.Email
  alias Swoosh.Adapters.Teneo

  @example_message_id "mid-3f9c0a@tlsrelay.teneo.be"

  setup do
    bypass = Bypass.open()

    config = [
      base_url: "http://localhost:#{bypass.port}",
      username: "mailclass-orders@tlsrelay.teneo.be",
      password: "relay-password",
      mailclass: "orders"
    ]

    valid_email =
      new()
      |> from("tony.stark@example.com")
      |> to("steve.rogers@example.com")
      |> subject("Hello, Avengers!")
      |> html_body("<h1>Hello</h1>")
      |> text_body("Hello")

    {:ok, bypass: bypass, config: config, valid_email: valid_email}
  end

  # The real API answers 200 with a JSON body and a text/html content type.
  defp respond(conn, body, status \\ 200) do
    conn
    |> Plug.Conn.put_resp_content_type("text/html")
    |> Plug.Conn.resp(status, body)
  end

  defp accepted(conn) do
    respond(
      conn,
      ~s({"success":1,"message_id":"#{@example_message_id}","result_reason":"success_immediate"})
    )
  end

  test "a valid email is sent with credentials in the body", %{
    bypass: bypass,
    config: config,
    valid_email: email
  } do
    Bypass.expect_once(bypass, "POST", "/api/v1/send.json", fn conn ->
      conn = parse(conn)

      assert conn.body_params == %{
               "username" => "mailclass-orders@tlsrelay.teneo.be",
               "password" => "relay-password",
               "message" => %{
                 "mailclass" => "orders",
                 "from_email" => "tony.stark@example.com",
                 "to" => [%{"email" => "steve.rogers@example.com"}],
                 "subject" => "Hello, Avengers!",
                 "html" => "<h1>Hello</h1>",
                 "text" => "Hello"
               }
             }

      assert Plug.Conn.get_req_header(conn, "authorization") == []

      accepted(conn)
    end)

    assert Teneo.deliver(email, config) == {:ok, %{id: @example_message_id}}
  end

  test "text-only email omits html", %{bypass: bypass, config: config} do
    email =
      new()
      |> from("tony.stark@example.com")
      |> to("steve.rogers@example.com")
      |> subject("Hello, Avengers!")
      |> text_body("Hello")

    Bypass.expect_once(bypass, "POST", "/api/v1/send.json", fn conn ->
      conn = parse(conn)
      message = conn.body_params["message"]

      assert message["text"] == "Hello"
      refute Map.has_key?(message, "html")

      accepted(conn)
    end)

    assert Teneo.deliver(email, config) == {:ok, %{id: @example_message_id}}
  end

  test "all recipient fields, names and reply-to", %{bypass: bypass, config: config} do
    email =
      new()
      |> from({"T Stark", "tony.stark@example.com"})
      |> to({"Steve Rogers", "steve.rogers@example.com"})
      |> to("natasha.romanoff@example.com")
      |> reply_to({"Hulk", "hulk.smash@example.com"})
      |> cc("hulk.smash@example.com")
      |> cc({"Janet Pym", "wasp.avengers@example.com"})
      |> bcc("thor.odinson@example.com")
      |> bcc({"Henry McCoy", "beast.avengers@example.com"})
      |> subject("Hello, Avengers!")
      |> text_body("Hello")

    Bypass.expect_once(bypass, "POST", "/api/v1/send.json", fn conn ->
      conn = parse(conn)
      message = conn.body_params["message"]

      assert message["from_email"] == "tony.stark@example.com"
      assert message["from_name"] == "T Stark"

      assert message["to"] == [
               %{"email" => "natasha.romanoff@example.com"},
               %{"email" => "steve.rogers@example.com", "name" => "Steve Rogers"}
             ]

      assert message["cc"] == [
               %{"email" => "wasp.avengers@example.com", "name" => "Janet Pym"},
               %{"email" => "hulk.smash@example.com"}
             ]

      assert message["bcc"] == ["beast.avengers@example.com", "thor.odinson@example.com"]
      assert message["headers"] == %{"Reply-To" => ~s("Hulk" <hulk.smash@example.com>)}

      accepted(conn)
    end)

    assert Teneo.deliver(email, config) == {:ok, %{id: @example_message_id}}
  end

  test "reply-to with a non-ASCII name is encoded", %{bypass: bypass, config: config} do
    email =
      new()
      |> from("tony.stark@example.com")
      |> to("steve.rogers@example.com")
      |> reply_to({"Zoë", "zoe@example.com"})
      |> text_body("Hello")

    Bypass.expect_once(bypass, "POST", "/api/v1/send.json", fn conn ->
      conn = parse(conn)

      assert conn.body_params["message"]["headers"] == %{
               "Reply-To" => "=?UTF-8?B?#{Base.encode64("Zoë")}?= <zoe@example.com>"
             }

      accepted(conn)
    end)

    assert Teneo.deliver(email, config) == {:ok, %{id: @example_message_id}}
  end

  test "line breaks that could add a header are rejected", %{
    config: config,
    valid_email: email
  } do
    injected = "x\r\nBcc: victim@example.com"

    for {invalid, reason} <- [
          {reply_to(email, {injected, "eve@example.com"}), :invalid_address},
          {reply_to(email, "eve@example.com\r\nBcc: victim@example.com"), :invalid_address},
          {subject(email, injected), :invalid_header},
          {header(email, "X-Custom", injected), :invalid_header},
          {put_provider_option(email, :tag, injected), :invalid_header},
          {attachment(email, Swoosh.Attachment.new({:data, "x"}, filename: injected)),
           :invalid_attachment},
          {attachment(
             email,
             Swoosh.Attachment.new({:data, "x"}, filename: "a.txt", content_type: injected)
           ), :invalid_attachment},
          {attachment(
             email,
             Swoosh.Attachment.new({:data, "x"},
               filename: "a.png",
               content_type: "image/png",
               type: :inline,
               cid: injected
             )
           ), :invalid_attachment},
          {from(email, {"Eve", "eve@example.com\r\nBcc: victim@example.com"}), :invalid_address},
          {to(email, {injected, "eve@example.com"}), :invalid_address},
          {cc(email, "eve@example.com\r\nBcc: victim@example.com"), :invalid_address},
          {bcc(email, "eve@example.com\r\nBcc: victim@example.com"), :invalid_address},
          {header(email, "X-Bad\r\nBcc: victim@example.com", "value"), :invalid_header},
          {subject(email, "x\0y"), :invalid_header},
          {header(email, "X-Custom", "x\0y"), :invalid_header},
          {put_provider_option(email, :tag, "x\0y"), :invalid_header}
        ] do
      assert {:error, {^reason, _}} = Teneo.deliver(invalid, config)
    end
  end

  test "tabs, non-ASCII names and non-string tags are still sent", %{
    bypass: bypass,
    config: config,
    valid_email: email
  } do
    email =
      email
      |> header("X-Custom", "a\tb")
      |> to({"Zoë Müller", "zoe@example.com"})
      |> reply_to({"Zoë", "zoe@example.com"})
      |> put_provider_option(:tag, :newsletter)

    Bypass.expect_once(bypass, "POST", "/api/v1/send.json", fn conn ->
      conn = parse(conn)
      assert conn.body_params["message"]["headers"]["X-Custom"] == "a\tb"
      assert %{"name" => "Zoë Müller"} = hd(conn.body_params["message"]["to"])

      accepted(conn)
    end)

    assert Teneo.deliver(email, config) == {:ok, %{id: @example_message_id}}
  end

  test "custom headers are sent", %{bypass: bypass, config: config, valid_email: email} do
    email =
      email
      |> header("X-Custom-Header", "custom-value")
      |> header("Message-ID", "<my-id@example.com>")

    Bypass.expect_once(bypass, "POST", "/api/v1/send.json", fn conn ->
      conn = parse(conn)

      assert conn.body_params["message"]["headers"] == %{
               "X-Custom-Header" => "custom-value",
               "Message-ID" => "<my-id@example.com>"
             }

      accepted(conn)
    end)

    assert Teneo.deliver(email, config) == {:ok, %{id: @example_message_id}}
  end

  test "tag and metadata become X-Tag and X-Metadata headers", %{
    bypass: bypass,
    config: config,
    valid_email: email
  } do
    email =
      email
      |> put_provider_option(:tag, "invoice")
      |> put_provider_option(:metadata, %{order_id: "4821"})

    Bypass.expect_once(bypass, "POST", "/api/v1/send.json", fn conn ->
      conn = parse(conn)
      headers = conn.body_params["message"]["headers"]

      assert headers["X-Tag"] == "invoice"
      assert Jason.decode!(headers["X-Metadata"]) == %{"order_id" => "4821"}

      accepted(conn)
    end)

    assert Teneo.deliver(email, config) == {:ok, %{id: @example_message_id}}
  end

  test "a header set with header/3 wins over the provider option", %{
    bypass: bypass,
    config: config,
    valid_email: email
  } do
    email =
      email
      |> header("x-tag", "from-header")
      |> put_provider_option(:tag, "from-option")

    Bypass.expect_once(bypass, "POST", "/api/v1/send.json", fn conn ->
      conn = parse(conn)
      assert conn.body_params["message"]["headers"] == %{"x-tag" => "from-header"}

      accepted(conn)
    end)

    assert Teneo.deliver(email, config) == {:ok, %{id: @example_message_id}}
  end

  test "idempotence key", %{bypass: bypass, config: config, valid_email: email} do
    email = put_provider_option(email, :idempotence_key, "order-4821-shipped")

    Bypass.expect_once(bypass, "POST", "/api/v1/send.json", fn conn ->
      conn = parse(conn)
      assert conn.body_params["message"]["idempotence_key"] == "order-4821-shipped"

      accepted(conn)
    end)

    assert Teneo.deliver(email, config) == {:ok, %{id: @example_message_id}}
  end

  test "a duplicate answer counts as accepted", %{
    bypass: bypass,
    config: config,
    valid_email: email
  } do
    Bypass.expect_once(bypass, "POST", "/api/v1/send.json", fn conn ->
      respond(
        conn,
        ~s({"success":1,"duplicate":1,"message_id":"#{@example_message_id}","result_reason":"duplicate"})
      )
    end)

    assert Teneo.deliver(email, config) == {:ok, %{id: @example_message_id}}
  end

  test "attachments and inline images", %{bypass: bypass, config: config, valid_email: email} do
    email =
      email
      |> attachment(
        Swoosh.Attachment.new({:data, "Test content"},
          filename: "test.txt",
          content_type: "text/plain"
        )
      )
      |> attachment(
        Swoosh.Attachment.new({:data, "png"},
          filename: "logo.png",
          content_type: "image/png",
          type: :inline,
          cid: "logo@example.com"
        )
      )

    Bypass.expect_once(bypass, "POST", "/api/v1/send.json", fn conn ->
      conn = parse(conn)

      # Swoosh keeps attachments newest first, so compare in a fixed order.
      attachments = Enum.sort_by(conn.body_params["message"]["attachments"], & &1["filename"])

      assert attachments == [
               %{
                 "filename" => "logo.png",
                 "content_type" => "image/png",
                 "content_base64" => "cG5n",
                 "content_disposition" => "inline",
                 "content_id" => "logo@example.com"
               },
               %{
                 "filename" => "test.txt",
                 "content_type" => "text/plain",
                 "content_base64" => "VGVzdCBjb250ZW50",
                 "content_disposition" => "attachment"
               }
             ]

      accepted(conn)
    end)

    assert Teneo.deliver(email, config) == {:ok, %{id: @example_message_id}}
  end

  test "attachments without a content type or cid get defaults", %{
    bypass: bypass,
    config: config,
    valid_email: email
  } do
    email =
      email
      |> attachment(Swoosh.Attachment.new({:data, "pdf"}, filename: "report.pdf"))
      |> attachment(Swoosh.Attachment.new({:data, "png"}, filename: "logo.png", type: :inline))

    Bypass.expect_once(bypass, "POST", "/api/v1/send.json", fn conn ->
      conn = parse(conn)
      attachments = Map.new(conn.body_params["message"]["attachments"], &{&1["filename"], &1})

      assert attachments["report.pdf"]["content_type"] == "application/pdf"
      refute Map.has_key?(attachments["report.pdf"], "content_id")
      assert attachments["logo.png"]["content_type"] == "image/png"
      assert attachments["logo.png"]["content_id"] == "logo.png"

      accepted(conn)
    end)

    assert Teneo.deliver(email, config) == {:ok, %{id: @example_message_id}}
  end

  test "an error answer with HTTP 200 is an error", %{
    bypass: bypass,
    config: config,
    valid_email: email
  } do
    Bypass.expect_once(bypass, "POST", "/api/v1/send.json", fn conn ->
      respond(
        conn,
        ~s({"success":0,"error":"incorrect username/password","result_reason":"request_error"})
      )
    end)

    assert Teneo.deliver(email, config) ==
             {:error,
              {200,
               %{
                 "success" => 0,
                 "error" => "incorrect username/password",
                 "result_reason" => "request_error"
               }}}
  end

  test "a message validation error is an error", %{
    bypass: bypass,
    config: config,
    valid_email: email
  } do
    Bypass.expect_once(bypass, "POST", "/api/v1/send.json", fn conn ->
      respond(
        conn,
        ~s({"success":0,"error":"invalid recipient address","result_reason":"message_validation_error"})
      )
    end)

    assert {:error, {200, %{"result_reason" => "message_validation_error"}}} =
             Teneo.deliver(email, config)
  end

  test "a body that is not JSON is an error", %{
    bypass: bypass,
    config: config,
    valid_email: email
  } do
    Bypass.expect_once(bypass, "POST", "/api/v1/send.json", fn conn ->
      respond(conn, "<html>Bad Gateway</html>", 502)
    end)

    assert Teneo.deliver(email, config) == {:error, {502, "<html>Bad Gateway</html>"}}
  end

  test "an empty 200 answer is an error", %{bypass: bypass, config: config, valid_email: email} do
    Bypass.expect_once(bypass, "POST", "/api/v1/send.json", fn conn ->
      respond(conn, "")
    end)

    assert Teneo.deliver(email, config) == {:error, {200, ""}}
  end

  test "a 5xx answer with a JSON body is an error", %{
    bypass: bypass,
    config: config,
    valid_email: email
  } do
    Bypass.expect_once(bypass, "POST", "/api/v1/send.json", fn conn ->
      respond(conn, ~s({"success":1,"message_id":"<x@y>"}), 500)
    end)

    assert {:error, {500, _}} = Teneo.deliver(email, config)
  end

  test "validate_config/1 with valid config", %{config: config} do
    assert Teneo.validate_config(config) == :ok
  end

  test "validate_config/1 with invalid config" do
    assert_raise(ArgumentError, ~r/to be set, got: \[\]/, fn ->
      Teneo.validate_config([])
    end)

    assert_raise(ArgumentError, ~r/:mailclass/, fn ->
      Teneo.validate_config(username: "u", password: "p")
    end)
  end
end
