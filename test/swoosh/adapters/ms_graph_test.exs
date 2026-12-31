defmodule Swoosh.Adapters.MsGraphTest do
  use Swoosh.AdapterCase, async: true

  import Swoosh.Email
  alias Swoosh.Adapters.MsGraph

  @success_response ""

  setup do
    bypass = Bypass.open()

    config = [
      base_url: "http://localhost:#{bypass.port}",
      auth: fn -> "fake-token" end
    ]

    valid_email =
      new()
      |> from("tony.stark@example.com")
      |> to("steve.rogers@example.com")
      |> subject("Hello, Avengers!")
      |> html_body("<h1>Hello</h1>")

    {:ok, bypass: bypass, valid_email: valid_email, config: config}
  end

  test "deliver/2 returns an error for a malformed address instead of raising",
       %{config: config, valid_email: valid_email} do
    # No Bypass expectation: any request to the API fails the test.
    config = Keyword.put(config, :auth, fn -> flunk("fetched a token") end)

    for email <- [
          put_to(valid_email, "[foo]@bar.com"),
          cc(valid_email, "[foo]@bar.com"),
          bcc(valid_email, "[foo]@bar.com"),
          reply_to(valid_email, "[foo]@bar.com"),
          from(valid_email, "[foo]@bar.com")
        ] do
      assert {:error, {:smtp_rfc5322_parse, _}} = MsGraph.deliver(email, config)
    end

    email = to(valid_email, ~s("foo@bar.com))

    assert {:error, {:smtp_rfc5322_scan, _}} = MsGraph.deliver(email, config)
  end

  test "a sent email results in :ok", %{bypass: bypass, config: config, valid_email: email} do
    Bypass.expect(bypass, fn conn ->
      conn = parse(conn)

      from_email = email.from |> elem(1)
      expected_path = "/users/" <> URI.encode(from_email, &URI.char_unreserved?/1) <> "/sendMail"

      {:ok, body, conn} = Plug.Conn.read_body(conn, [])
      decoded_body = Base.decode64!(body)

      parts = decoded_body |> String.split("\r\n")

      assert "Content-Type: text/html;" in parts
      assert "From: tony.stark@example.com" in parts
      assert "To: steve.rogers@example.com" in parts
      assert "Subject: Hello, Avengers!" in parts

      assert expected_path == conn.request_path
      assert "POST" == conn.method

      Plug.Conn.resp(conn, 202, @success_response)
    end)

    assert MsGraph.deliver(email, config) ==
             {:ok, %{}}
  end

  test "deliver/1 with all fields returns :ok", %{bypass: bypass, config: config} do
    email =
      new()
      |> from({"T Stark", "tony.stark@example.com"})
      |> to({"Steve Rogers", "steve.rogers@example.com"})
      |> to("wasp.avengers@example.com")
      |> reply_to("office.avengers@example.com")
      |> cc({"Bruce Banner", "hulk.smash@example.com"})
      |> cc("thor.odinson@example.com")
      |> bcc({"Clinton Francis Barton", "hawk.eye@example.com"})
      |> bcc("beast.avengers@example.com")
      |> subject("Hello, Avengers!")
      |> html_body("<h1>Hello</h1>")
      |> text_body("Hello")

    from_email = email.from |> elem(1)

    Bypass.expect(bypass, fn conn ->
      conn = parse(conn)
      expected_path = "/users/" <> URI.encode(from_email, &URI.char_unreserved?/1) <> "/sendMail"

      {:ok, body, conn} = Plug.Conn.read_body(conn, [])
      decoded_body = Base.decode64!(body)

      parts = decoded_body |> String.split("\r\n")

      assert "From: T Stark <tony.stark@example.com>" in parts

      to = Enum.find(parts, fn part -> String.starts_with?(part, "To:") end)
      assert String.contains?(to, "wasp.avengers@example.com")
      assert String.contains?(to, "Steve Rogers <steve.rogers@example.com>")

      cc = Enum.find(parts, fn part -> String.starts_with?(part, "Cc:") end)
      assert String.contains?(cc, "thor.odinson@example.com")
      assert String.contains?(cc, "Bruce Banner <hulk.smash@example.com>")

      assert decoded_body =~ ~r/^Bcc: /m
      assert decoded_body =~ "beast.avengers@example.com"
      assert decoded_body =~ "Clinton Francis Barton <hawk.eye@example.com>"

      assert "Reply-To: office.avengers@example.com" in parts
      assert "Subject: Hello, Avengers!" in parts
      assert "Content-Type: text/html;" in parts
      assert "Content-Type: text/plain;" in parts
      assert "<h1>Hello</h1>" in parts
      assert "Hello" in parts

      assert expected_path == conn.request_path
      assert "POST" == conn.method

      Plug.Conn.resp(conn, 202, @success_response)
    end)

    assert MsGraph.deliver(email, config) ==
             {:ok, %{}}
  end

  test "deliver/1 with custom headers returns :ok", %{bypass: bypass, config: config} do
    email =
      new()
      |> from("tony.stark@example.com")
      |> to("steve.rogers@example.com")
      |> subject("Hello, Avengers!")
      |> html_body("<h1>Hello</h1>")
      |> header("In-Reply-To", "<1234@example.com>")
      |> header("X-Accept-Language", "en")
      |> header("X-Mailer", "swoosh")

    from_email = email.from |> elem(1)

    Bypass.expect(bypass, fn conn ->
      conn = parse(conn)
      expected_path = "/users/" <> URI.encode(from_email, &URI.char_unreserved?/1) <> "/sendMail"

      {:ok, body, conn} = Plug.Conn.read_body(conn, [])
      decoded_body = Base.decode64!(body)

      parts = decoded_body |> String.split("\r\n")

      assert "In-Reply-To: <1234@example.com>" in parts
      assert "X-Accept-Language: en" in parts
      assert "X-Mailer: swoosh" in parts

      assert expected_path == conn.request_path
      assert "POST" == conn.method

      Plug.Conn.resp(conn, 202, @success_response)
    end)

    assert MsGraph.deliver(email, config) ==
             {:ok, %{}}
  end

  test "deliver/1 with 4xx response", %{bypass: bypass, config: config, valid_email: email} do
    Bypass.expect(bypass, fn conn ->
      Plug.Conn.resp(conn, 401, "Forbidden")
    end)

    assert MsGraph.deliver(email, config) == {:error, {401, "Forbidden"}}
  end

  test "validate_config/1 with valid config", %{config: config} do
    assert MsGraph.validate_config(config) == :ok
  end

  test "validate_config/1 with invalid config" do
    assert_raise ArgumentError,
                 """
                 expected [:auth] to be set, got: []
                 """,
                 fn ->
                   MsGraph.validate_config([])
                 end
  end

  test ":auth config as anonymous fn succeeds", %{
    bypass: bypass,
    config: config,
    valid_email: email
  } do
    config = config |> Keyword.put(:auth, fn -> "fake-token-from-fn" end)

    Bypass.expect(bypass, fn conn ->
      conn = parse(conn)

      assert {"authorization", "Bearer fake-token-from-fn"} in conn.req_headers

      Plug.Conn.resp(conn, 202, @success_response)
    end)

    assert MsGraph.deliver(email, config) ==
             {:ok, %{}}
  end

  test ":auth config as string succeeds", %{bypass: bypass, config: config, valid_email: email} do
    config = config |> Keyword.put(:auth, "fake-token-from-string")

    Bypass.expect(bypass, fn conn ->
      conn = parse(conn)

      assert {"authorization", "Bearer fake-token-from-string"} in conn.req_headers

      Plug.Conn.resp(conn, 202, @success_response)
    end)

    assert MsGraph.deliver(email, config) ==
             {:ok, %{}}
  end

  test ":auth config as MFA tuple succeeds", %{bypass: bypass, config: config, valid_email: email} do
    config = config |> Keyword.put(:auth, {__MODULE__, :auth, ["a", "b", "c"]})

    Bypass.expect(bypass, fn conn ->
      conn = parse(conn)

      assert {"authorization", "Bearer fake-token-from-mfa-tuple"} in conn.req_headers

      Plug.Conn.resp(conn, 202, @success_response)
    end)

    assert MsGraph.deliver(email, config) ==
             {:ok, %{}}
  end

  test ":url config utilizes given url in full", %{
    bypass: bypass,
    config: config,
    valid_email: email
  } do
    custom_path = "/v1.0/some_other_custom_path"
    url = "http://localhost:#{bypass.port}#{custom_path}"
    config = config |> Keyword.put(:url, url)

    Bypass.expect(bypass, fn conn ->
      conn = parse(conn)

      assert custom_path == conn.request_path

      Plug.Conn.resp(conn, 202, @success_response)
    end)

    assert MsGraph.deliver(email, config) ==
             {:ok, %{}}
  end

  test "from address with URL-special chars is percent-encoded to prevent path injection", %{
    bypass: bypass,
    config: config
  } do
    # An attacker-controlled 'from' with '/' would escape the /users/{from}/sendMail
    # segment and redirect the authenticated request to a different Graph endpoint.
    email =
      new()
      |> from("evil/inject@example.com")
      |> to("target@example.com")
      |> subject("Test")
      |> html_body("<p>test</p>")

    Bypass.expect(bypass, fn conn ->
      conn = parse(conn)
      # Injection would split the path into 4+ segments; encoding keeps it at 3.
      assert length(conn.path_info) == 3
      assert List.first(conn.path_info) == "users"
      assert List.last(conn.path_info) == "sendMail"
      Plug.Conn.resp(conn, 202, @success_response)
    end)

    assert MsGraph.deliver(email, config) == {:ok, %{}}
  end

  test "from address with '?' is percent-encoded to prevent query string injection", %{
    bypass: bypass,
    config: config
  } do
    email =
      new()
      |> from("evil?injected=true@example.com")
      |> to("target@example.com")
      |> subject("Test")
      |> html_body("<p>test</p>")

    Bypass.expect(bypass, fn conn ->
      conn = parse(conn)
      # Without encoding, '?' would start an attacker-controlled query string
      assert conn.query_string == ""
      assert String.ends_with?(conn.request_path, "/sendMail")
      Plug.Conn.resp(conn, 202, @success_response)
    end)

    assert MsGraph.deliver(email, config) == {:ok, %{}}
  end

  def auth(_a, _b, _c) do
    "fake-token-from-mfa-tuple"
  end
end
