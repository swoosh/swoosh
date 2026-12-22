defmodule Swoosh.Adapters.SendlyTest do
  use Swoosh.AdapterCase, async: true

  import Plug.Conn, only: [get_req_header: 2, resp: 3]
  import Swoosh.Email

  alias Swoosh.Adapters.Sendly
  alias Swoosh.Attachment
  alias Swoosh.Mailer

  @endpoint "/api/v1/emails"
  @receipt %{
    "id" => "6f5c1c2e-0f7e-4d5e-9d3c-1d6a5b0c9a11",
    "status" => "PENDING",
    "to" => "recipient@example.com",
    "from" => "sender@example.com"
  }

  setup do
    bypass = Bypass.open()

    config = [
      adapter: Sendly,
      api_key: "sk_test_key",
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
      assert get_req_header(conn, "authorization") == ["Bearer sk_test_key"]
      assert get_req_header(conn, "content-type") == ["application/json"]
      assert get_req_header(conn, "idempotency-key") == []

      assert parse(conn).body_params == %{
               "from" => "sender@example.com",
               "to" => "recipient@example.com",
               "subject" => "Welcome",
               "body" => "<h1>Hello</h1>"
             }

      respond(conn, 202, @receipt)
    end)

    assert Mailer.deliver(context.email, context.config) == {:ok, %{id: @receipt["id"]}}
  end

  test "sends the text body when there is no HTML body", context do
    email =
      new()
      |> from("sender@example.com")
      |> to("recipient@example.com")
      |> subject("Plain")
      |> text_body("Hello <world> & team")

    Bypass.expect_once(context.bypass, "POST", @endpoint, fn conn ->
      assert parse(conn).body_params["body"] == "Hello <world> & team"

      respond(conn, 202, @receipt)
    end)

    assert Mailer.deliver(email, context.config) == {:ok, %{id: @receipt["id"]}}
  end

  test "sends the HTML body and drops the text body when both are set", context do
    email = text_body(context.email, "Hello")

    Bypass.expect_once(context.bypass, "POST", @endpoint, fn conn ->
      assert parse(conn).body_params["body"] == "<h1>Hello</h1>"

      respond(conn, 202, @receipt)
    end)

    assert Mailer.deliver(email, context.config) == {:ok, %{id: @receipt["id"]}}
  end

  test "sends named sender and recipient, cc, bcc, reply, headers and provider options",
       context do
    email =
      context.email
      |> from({"Support", "sender@example.com"})
      |> put_to({"Jane Doe", "jane@example.com"})
      |> cc({"Team", "team@example.com"})
      |> cc("ops@example.com")
      |> bcc("archive@example.com")
      |> reply_to({"Replies", "replies@example.com"})
      |> header("X-Ticket", "123")
      |> put_provider_option(:idempotency_key, "order-42")
      |> put_provider_option(:tags, ["welcome", "order_42"])
      |> put_provider_option(:priority, "high")
      |> put_provider_option(:list_unsubscribe, "https://example.com/unsubscribe?token=abc")

    Bypass.expect_once(context.bypass, "POST", @endpoint, fn conn ->
      assert get_req_header(conn, "idempotency-key") == ["order-42"]

      assert parse(conn).body_params == %{
               "from" => %{"email" => "sender@example.com", "name" => "Support"},
               "to" => %{"email" => "jane@example.com", "name" => "Jane Doe"},
               "cc" => ["ops@example.com", "team@example.com"],
               "bcc" => ["archive@example.com"],
               "reply" => "replies@example.com",
               "subject" => "Welcome",
               "body" => "<h1>Hello</h1>",
               "headers" => %{"X-Ticket" => "123"},
               "tags" => ["welcome", "order_42"],
               "priority" => "high",
               "listUnsubscribe" => "https://example.com/unsubscribe?token=abc"
             }

      respond(conn, 202, @receipt)
    end)

    assert Mailer.deliver(email, context.config) == {:ok, %{id: @receipt["id"]}}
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
      |> attachment(Attachment.new({:data, <<1, 2>>}, filename: "pixel.png", type: :inline))
      |> attachment(
        Attachment.new({:data, <<3>>}, filename: "spacer.gif", type: :inline, cid: "")
      )

    Bypass.expect_once(context.bypass, "POST", @endpoint, fn conn ->
      assert parse(conn).body_params["attachments"] == [
               %{
                 "filename" => "spacer.gif",
                 "content" => "Aw==",
                 "contentType" => "image/gif",
                 "disposition" => "inline",
                 "contentId" => "spacer.gif"
               },
               %{
                 "filename" => "pixel.png",
                 "content" => "AQI=",
                 "contentType" => "image/png",
                 "disposition" => "inline",
                 "contentId" => "pixel.png"
               },
               %{
                 "filename" => "logo.png",
                 "content" => "AP8=",
                 "contentType" => "image/png",
                 "disposition" => "inline",
                 "contentId" => "logo"
               },
               %{
                 "filename" => "hello.txt",
                 "content" => "aGVsbG8=",
                 "contentType" => "text/plain",
                 "disposition" => "attachment"
               }
             ]

      respond(conn, 202, @receipt)
    end)

    assert Mailer.deliver(email, context.config) == {:ok, %{id: @receipt["id"]}}
  end

  test "returns error for multiple to addresses", context do
    email = to(context.email, "second@example.com")

    assert Mailer.deliver(email, context.config) == {:error, :multiple_to_not_supported}
  end

  test "returns error for multiple reply-to addresses", context do
    email = reply_to(context.email, [{"One", "one@example.com"}, {"Two", "two@example.com"}])

    assert Mailer.deliver(email, context.config) == {:error, :multiple_reply_to_not_supported}
  end

  test "accepts a reply-to list with a single address", context do
    email = reply_to(context.email, [{"One", "one@example.com"}])

    Bypass.expect_once(context.bypass, "POST", @endpoint, fn conn ->
      assert parse(conn).body_params["reply"] == "one@example.com"

      respond(conn, 202, @receipt)
    end)

    assert Mailer.deliver(email, context.config) == {:ok, %{id: @receipt["id"]}}
  end

  test "returns error for attachment without filename", context do
    email = attachment(context.email, Attachment.new({:data, "hello"}, filename: ""))

    assert Mailer.deliver(email, context.config) == {:error, :attachment_filename_required}
  end

  test "returns error for line breaks in a display name, subject and header value", context do
    assert {:error, {:invalid_address, _}} =
             Sendly.deliver(
               put_to(context.email, {"Jane\r\nBcc: x@example.com", "jane@example.com"}),
               context.config
             )

    assert {:error, {:invalid_header, "Subject"}} =
             Sendly.deliver(subject(context.email, "Hi\r\nBcc: x@example.com"), context.config)

    assert {:error, {:invalid_header, "X-Ticket"}} =
             Sendly.deliver(
               header(context.email, "X-Ticket", "1\nBcc: x@example.com"),
               context.config
             )
  end

  test "returns error for invalid idempotency_key", context do
    for bad_key <- ["", String.duplicate("a", 256), 123, :key, "bad\nkey"] do
      email = put_provider_option(context.email, :idempotency_key, bad_key)

      assert Sendly.deliver(email, context.config) == {:error, :invalid_idempotency_key}
    end
  end

  test "accepts an idempotency_key of 255 characters", context do
    key = String.duplicate("k", 255)
    email = put_provider_option(context.email, :idempotency_key, key)

    Bypass.expect_once(context.bypass, "POST", @endpoint, fn conn ->
      assert get_req_header(conn, "idempotency-key") == [key]

      respond(conn, 202, @receipt)
    end)

    assert Mailer.deliver(email, context.config) == {:ok, %{id: @receipt["id"]}}
  end

  test "returns the decoded problem document on a non-2xx response", context do
    problem = %{
      "type" => "https://docs.sendly.now/api-reference/errors#domain_not_allowed",
      "title" => "Domain not allowed",
      "status" => 403,
      "code" => "domain_not_allowed"
    }

    Bypass.expect_once(context.bypass, "POST", @endpoint, fn conn ->
      conn
      |> Plug.Conn.put_resp_content_type("application/problem+json")
      |> resp(403, Swoosh.json_library().encode!(problem))
    end)

    assert Mailer.deliver(context.email, context.config) == {:error, {403, problem}}
  end

  test "returns the raw body on a non-2xx response that is not JSON", context do
    Bypass.expect_once(context.bypass, "POST", @endpoint, fn conn ->
      conn
      |> Plug.Conn.put_resp_content_type("text/plain")
      |> resp(502, "bad gateway")
    end)

    assert Mailer.deliver(context.email, context.config) == {:error, {502, "bad gateway"}}
  end

  test "returns ok without an id when a 2xx response has no readable receipt", context do
    for body <- ["not-json", ~s({"status":"PENDING"}), ~s({"id":""})] do
      Bypass.expect_once(context.bypass, "POST", @endpoint, fn conn ->
        conn
        |> Plug.Conn.put_resp_content_type("application/json")
        |> resp(202, body)
      end)

      assert Mailer.deliver(context.email, context.config) == {:ok, %{}}
    end
  end

  test "returns the transport error", context do
    Bypass.down(context.bypass)

    assert {:error, _reason} = Mailer.deliver(context.email, context.config)
  end

  test "validate_config rejects a missing or unsafe api_key" do
    assert :ok == Sendly.validate_config(api_key: "sk_abc")

    assert_raise ArgumentError, fn -> Sendly.validate_config([]) end
    assert_raise ArgumentError, fn -> Sendly.validate_config(api_key: "") end
    assert_raise ArgumentError, fn -> Sendly.validate_config(api_key: "bad key\n") end
  end

  defp respond(conn, status, body) do
    conn
    |> Plug.Conn.put_resp_content_type("application/json")
    |> resp(status, Swoosh.json_library().encode!(body))
  end
end

defmodule Swoosh.Adapters.SendlyClientContractTest do
  use ExUnit.Case, async: false

  import Swoosh.Email

  defmodule Client do
    @behaviour Swoosh.ApiClient

    @impl true
    def post(url, _headers, _body, _email) when is_binary(url) do
      send(self(), {:request_url, url})
      {:error, :test_transport_failure}
    end
  end

  setup do
    previous_client = Application.fetch_env!(:swoosh, :api_client)
    Application.put_env(:swoosh, :api_client, Client)
    on_exit(fn -> Application.put_env(:swoosh, :api_client, previous_client) end)

    email =
      new()
      |> from("sender@example.com")
      |> to("recipient@example.com")
      |> subject("Welcome")
      |> html_body("<p>Hello</p>")

    config = [adapter: Swoosh.Adapters.Sendly, api_key: "sk_test_key"]

    {:ok, email: email, config: config}
  end

  for base_url <- [nil, "", "/"] do
    test "uses the default endpoint when base_url is #{inspect(base_url)}", context do
      config =
        if unquote(base_url) == nil do
          context.config
        else
          Keyword.put(context.config, :base_url, unquote(base_url))
        end

      assert Swoosh.Mailer.deliver(context.email, config) == {:error, :test_transport_failure}
      assert_received {:request_url, "https://api.sendly.now/api/v1/emails"}
    end
  end

  test "removes trailing slashes from the configured base URL", context do
    config = Keyword.put(context.config, :base_url, "https://sendly.example///")

    assert Swoosh.Mailer.deliver(context.email, config) == {:error, :test_transport_failure}
    assert_received {:request_url, "https://sendly.example/api/v1/emails"}
  end
end
