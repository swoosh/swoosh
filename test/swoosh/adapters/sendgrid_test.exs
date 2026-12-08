defmodule Swoosh.Adapters.SendgridTest do
  use Swoosh.AdapterCase, async: true

  import Swoosh.Email
  alias Swoosh.Adapters.Sendgrid

  setup do
    bypass = Bypass.open()
    config = [api_key: "123", base_url: "http://localhost:#{bypass.port}"]

    valid_email =
      new()
      |> from("tony.stark@example.com")
      |> to("steve.rogers@example.com")
      |> subject("Hello, Avengers!")
      |> html_body("<h1>Hello</h1>")
      |> text_body("Hello")

    {:ok, bypass: bypass, config: config, valid_email: valid_email}
  end

  defp respond_with(conn, body: body, id: id) do
    conn
    |> Plug.Conn.put_resp_header("X-Message-Id", id)
    |> Plug.Conn.resp(200, body)
  end

  test "successful delivery returns :ok for gzip emails", %{
    bypass: bypass,
    config: config,
    valid_email: email
  } do
    Bypass.expect(bypass, fn conn ->
      conn = parse(conn)

      body_params = %{
        "from" => %{"email" => "tony.stark@example.com"},
        "personalizations" => [%{"to" => [%{"email" => "steve.rogers@example.com"}]}],
        "content" => [
          %{"type" => "text/plain", "value" => "Hello"},
          %{"type" => "text/html", "value" => "<h1>Hello</h1>"}
        ],
        "subject" => "Hello, Avengers!"
      }

      assert body_params == conn.body_params
      assert "/mail/send" == conn.request_path
      assert "POST" == conn.method
      assert {"content-encoding", "gzip"} in conn.req_headers
      assert body_params == conn.body_params

      respond_with(conn, body: "{\"message\":\"success\"}", id: "123-xyz")
    end)

    config = Keyword.put(config, :compress, true)
    assert Sendgrid.deliver(email, config) == {:ok, %{id: "123-xyz"}}
  end

  test "successful delivery returns :ok", %{bypass: bypass, config: config, valid_email: email} do
    Bypass.expect(bypass, fn conn ->
      conn = parse(conn)

      body_params = %{
        "from" => %{"email" => "tony.stark@example.com"},
        "personalizations" => [%{"to" => [%{"email" => "steve.rogers@example.com"}]}],
        "content" => [
          %{"type" => "text/plain", "value" => "Hello"},
          %{"type" => "text/html", "value" => "<h1>Hello</h1>"}
        ],
        "subject" => "Hello, Avengers!"
      }

      assert body_params == conn.body_params
      assert "/mail/send" == conn.request_path
      assert "POST" == conn.method

      respond_with(conn, body: "{\"message\":\"success\"}", id: "123-xyz")
    end)

    assert Sendgrid.deliver(email, config) == {:ok, %{id: "123-xyz"}}
  end

  test "text-only delivery returns :ok", %{bypass: bypass, config: config} do
    email =
      new()
      |> from("tony.stark@example.com")
      |> to("steve.rogers@example.com")
      |> subject("Hello, Avengers!")
      |> text_body("Hello")

    Bypass.expect(bypass, fn conn ->
      conn = parse(conn)

      body_params = %{
        "from" => %{"email" => "tony.stark@example.com"},
        "personalizations" => [%{"to" => [%{"email" => "steve.rogers@example.com"}]}],
        "content" => [%{"type" => "text/plain", "value" => "Hello"}],
        "subject" => "Hello, Avengers!"
      }

      assert body_params == conn.body_params
      assert "/mail/send" == conn.request_path
      assert "POST" == conn.method

      respond_with(conn, body: "{\"message\":\"success\"}", id: "123-xyz")
    end)

    assert Sendgrid.deliver(email, config) == {:ok, %{id: "123-xyz"}}
  end

  test "html-only delivery returns :ok", %{bypass: bypass, config: config} do
    email =
      new()
      |> from("tony.stark@example.com")
      |> to("steve.rogers@example.com")
      |> subject("Hello, Avengers!")
      |> html_body("<h1>Hello</h1>")

    Bypass.expect(bypass, fn conn ->
      conn = parse(conn)

      body_params = %{
        "from" => %{"email" => "tony.stark@example.com"},
        "personalizations" => [%{"to" => [%{"email" => "steve.rogers@example.com"}]}],
        "content" => [%{"type" => "text/html", "value" => "<h1>Hello</h1>"}],
        "subject" => "Hello, Avengers!"
      }

      assert body_params == conn.body_params
      assert "/mail/send" == conn.request_path
      assert "POST" == conn.method

      respond_with(conn, body: "{\"message\":\"success\"}", id: "123-xyz")
    end)

    assert Sendgrid.deliver(email, config) == {:ok, %{id: "123-xyz"}}
  end

  test "deliver/1 with all fields returns :ok", %{bypass: bypass, config: config} do
    email =
      new()
      |> from({"T Stark", "tony.stark@example.com"})
      |> to({"Steve Rogers", "steve.rogers@example.com"})
      |> reply_to("hulk.smash@example.com")
      |> cc("hulk.smash@example.com")
      |> cc({"Janet Pym", "wasp.avengers@example.com"})
      |> bcc("thor.odinson@example.com")
      |> bcc({"Henry McCoy", "beast.avengers@example.com"})
      |> subject("Hello, Avengers!")
      |> html_body("<h1>Hello</h1>")
      |> text_body("Hello")

    Bypass.expect(bypass, fn conn ->
      conn = parse(conn)

      body_params = %{
        "from" => %{"name" => "T Stark", "email" => "tony.stark@example.com"},
        "reply_to" => %{"email" => "hulk.smash@example.com"},
        "personalizations" => [
          %{
            "to" => [%{"name" => "Steve Rogers", "email" => "steve.rogers@example.com"}],
            "cc" => [
              %{"name" => "Janet Pym", "email" => "wasp.avengers@example.com"},
              %{"email" => "hulk.smash@example.com"}
            ],
            "bcc" => [
              %{"name" => "Henry McCoy", "email" => "beast.avengers@example.com"},
              %{"email" => "thor.odinson@example.com"}
            ]
          }
        ],
        "content" => [
          %{"type" => "text/plain", "value" => "Hello"},
          %{"type" => "text/html", "value" => "<h1>Hello</h1>"}
        ],
        "subject" => "Hello, Avengers!"
      }

      assert body_params == conn.body_params
      assert "/mail/send" == conn.request_path
      assert "POST" == conn.method

      respond_with(conn, body: "{\"message\":\"success\"}", id: "123-xyz")
    end)

    assert Sendgrid.deliver(email, config) == {:ok, %{id: "123-xyz"}}
  end

  test "deliver/1 with custom variables returns :ok", %{bypass: bypass, config: config} do
    email =
      new()
      |> from({"T Stark", "tony.stark@example.com"})
      |> to({"Steve Rogers", "steve.rogers@example.com"})
      |> subject("Hello, Avengers!")
      |> html_body("<h1>Hello</h1>")
      |> put_provider_option(:custom_args, %{
        my_var: %{my_message_id: 123},
        my_other_var: %{my_other_id: 1, stuff: 2}
      })

    Bypass.expect(bypass, fn conn ->
      conn = parse(conn)

      body_params = %{
        "from" => %{"name" => "T Stark", "email" => "tony.stark@example.com"},
        "personalizations" => [
          %{
            "to" => [%{"name" => "Steve Rogers", "email" => "steve.rogers@example.com"}],
            "custom_args" => %{
              "my_var" => %{"my_message_id" => 123},
              "my_other_var" => %{"stuff" => 2, "my_other_id" => 1}
            }
          }
        ],
        "content" => [
          %{"type" => "text/html", "value" => "<h1>Hello</h1>"}
        ],
        "subject" => "Hello, Avengers!"
      }

      assert body_params == conn.body_params
      assert "/mail/send" == conn.request_path
      assert "POST" == conn.method

      respond_with(conn, body: "{\"message\":\"success\"}", id: "123-xyz")
    end)

    assert Sendgrid.deliver(email, config) == {:ok, %{id: "123-xyz"}}
  end

  test "deliver/1 with multiple reply_to returns :ok", %{bypass: bypass, config: config} do
    email =
      new()
      |> from({"T Stark", "tony.stark@example.com"})
      |> to({"Steve Rogers", "steve.rogers@example.com"})
      |> reply_to(["hulk.smash@example.com", "avengers.office@example.com"])
      |> subject("Hello, Avengers!")
      |> text_body("Hello")

    Bypass.expect(bypass, fn conn ->
      conn = parse(conn)

      body_params = %{
        "from" => %{"name" => "T Stark", "email" => "tony.stark@example.com"},
        "reply_to_list" => [
          %{"email" => "hulk.smash@example.com"},
          %{"email" => "avengers.office@example.com"}
        ],
        "personalizations" => [
          %{
            "to" => [%{"name" => "Steve Rogers", "email" => "steve.rogers@example.com"}]
          }
        ],
        "content" => [
          %{"type" => "text/plain", "value" => "Hello"}
        ],
        "subject" => "Hello, Avengers!"
      }

      assert body_params == conn.body_params
      assert "/mail/send" == conn.request_path
      assert "POST" == conn.method

      respond_with(conn, body: "{\"message\":\"success\"}", id: "123-xyz")
    end)

    assert Sendgrid.deliver(email, config) == {:ok, %{id: "123-xyz"}}
  end

  test "deliver/1 with template_id returns :ok", %{bypass: bypass, config: config} do
    email =
      new()
      |> from({"T Stark", "tony.stark@example.com"})
      |> to({"Steve Rogers", "steve.rogers@example.com"})
      |> subject("Hello, Avengers!")
      |> html_body("<h1>Hello</h1>")
      |> text_body("Hello")
      |> put_provider_option(:template_id, "Welcome")

    Bypass.expect(bypass, fn conn ->
      conn = parse(conn)

      body_params = %{
        "from" => %{"name" => "T Stark", "email" => "tony.stark@example.com"},
        "personalizations" => [
          %{
            "to" => [%{"name" => "Steve Rogers", "email" => "steve.rogers@example.com"}]
          }
        ],
        "content" => [
          %{"type" => "text/plain", "value" => "Hello"},
          %{"type" => "text/html", "value" => "<h1>Hello</h1>"}
        ],
        "subject" => "Hello, Avengers!",
        "template_id" => "Welcome"
      }

      assert body_params == conn.body_params
      assert "/mail/send" == conn.request_path
      assert "POST" == conn.method

      respond_with(conn, body: "{\"message\":\"success\"}", id: "123-xyz")
    end)

    assert Sendgrid.deliver(email, config) == {:ok, %{id: "123-xyz"}}
  end

  test "deliver/1 with substitutions returns :ok", %{bypass: bypass, config: config} do
    email =
      new()
      |> from({"T Stark", "tony.stark@example.com"})
      |> to({"Steve Rogers", "steve.rogers@example.com"})
      |> subject("Hello, Avengers!")
      |> html_body("<h1>Hello</h1>")
      |> text_body("Hello")
      |> put_provider_option(:substitutions, %{"-name-" => "Steve Rogers"})

    Bypass.expect(bypass, fn conn ->
      conn = parse(conn)

      body_params = %{
        "from" => %{"name" => "T Stark", "email" => "tony.stark@example.com"},
        "personalizations" => [
          %{
            "to" => [%{"name" => "Steve Rogers", "email" => "steve.rogers@example.com"}],
            "substitutions" => %{"-name-" => "Steve Rogers"}
          }
        ],
        "content" => [
          %{"type" => "text/plain", "value" => "Hello"},
          %{"type" => "text/html", "value" => "<h1>Hello</h1>"}
        ],
        "subject" => "Hello, Avengers!"
      }

      assert body_params == conn.body_params
      assert "/mail/send" == conn.request_path
      assert "POST" == conn.method

      respond_with(conn, body: "{\"message\":\"success\"}", id: "123-xyz")
    end)

    assert Sendgrid.deliver(email, config) == {:ok, %{id: "123-xyz"}}
  end

  test "deliver/1 with dynamic_template_data returns :ok", %{bypass: bypass, config: config} do
    email =
      new()
      |> from({"T Stark", "tony.stark@example.com"})
      |> to({"Steve Rogers", "steve.rogers@example.com"})
      |> subject("Hello, Avengers!")
      |> html_body("<h1>Hello</h1>")
      |> text_body("Hello")
      |> put_provider_option(:dynamic_template_data, %{"name" => "Steve Rogers"})

    Bypass.expect(bypass, fn conn ->
      conn = parse(conn)

      body_params = %{
        "from" => %{"name" => "T Stark", "email" => "tony.stark@example.com"},
        "personalizations" => [
          %{
            "to" => [%{"name" => "Steve Rogers", "email" => "steve.rogers@example.com"}],
            "dynamic_template_data" => %{"name" => "Steve Rogers"}
          }
        ],
        "content" => [
          %{"type" => "text/plain", "value" => "Hello"},
          %{"type" => "text/html", "value" => "<h1>Hello</h1>"}
        ],
        "subject" => "Hello, Avengers!"
      }

      assert body_params == conn.body_params
      assert "/mail/send" == conn.request_path
      assert "POST" == conn.method

      respond_with(conn, body: "{\"message\":\"success\"}", id: "123-xyz")
    end)

    assert Sendgrid.deliver(email, config) == {:ok, %{id: "123-xyz"}}
  end

  test "deliver/1 with custom headers returns :ok", %{bypass: bypass, config: config} do
    email =
      new()
      |> from({"T Stark", "tony.stark@example.com"})
      |> to({"Steve Rogers", "steve.rogers@example.com"})
      |> subject("Hello, Avengers!")
      |> html_body("<h1>Hello</h1>")
      |> text_body("Hello")
      |> header("In-Reply-To", "<1234@example.com>")
      |> header("X-Accept-Language", "en")
      |> header("X-Mailer", "swoosh")

    Bypass.expect(bypass, fn conn ->
      conn = parse(conn)

      body_params = %{
        "from" => %{"name" => "T Stark", "email" => "tony.stark@example.com"},
        "personalizations" => [
          %{
            "to" => [%{"name" => "Steve Rogers", "email" => "steve.rogers@example.com"}]
          }
        ],
        "content" => [
          %{"type" => "text/plain", "value" => "Hello"},
          %{"type" => "text/html", "value" => "<h1>Hello</h1>"}
        ],
        "subject" => "Hello, Avengers!",
        "headers" => %{
          "In-Reply-To" => "<1234@example.com>",
          "X-Accept-Language" => "en",
          "X-Mailer" => "swoosh"
        }
      }

      assert body_params == conn.body_params
      assert "/mail/send" == conn.request_path
      assert "POST" == conn.method

      respond_with(conn, body: "{\"message\":\"success\"}", id: "123-xyz")
    end)

    assert Sendgrid.deliver(email, config) == {:ok, %{id: "123-xyz"}}
  end

  test "deliver/1 with inline attachments uses each cid, or the filename without one", %{
    bypass: bypass,
    config: config,
    valid_email: email
  } do
    email =
      email
      |> attachment(
        Swoosh.Attachment.new("test/support/attachment.txt", type: :inline, cid: "custom-cid")
      )
      |> attachment(
        Swoosh.Attachment.new({:data, "image-data"},
          filename: "logo.png",
          content_type: "image/png",
          type: :inline
        )
      )

    Bypass.expect(bypass, fn conn ->
      conn = parse(conn)
      content_ids = Map.new(conn.body_params["attachments"], &{&1["filename"], &1["content_id"]})
      assert content_ids == %{"attachment.txt" => "custom-cid", "logo.png" => "logo.png"}

      respond_with(conn, body: "{\"message\":\"success\"}", id: "123-xyz")
    end)

    assert Sendgrid.deliver(email, config) == {:ok, %{id: "123-xyz"}}
  end

  test "deliver/1 with 429 response", %{bypass: bypass, config: config, valid_email: email} do
    errors = "{\"errors\":[{\"field\": null, \"message\": \"too many requests\"}]}"

    Bypass.expect(bypass, &Plug.Conn.resp(&1, 429, errors))

    response =
      {:error, {429, %{"errors" => [%{"field" => nil, "message" => "too many requests"}]}}}

    assert Sendgrid.deliver(email, config) == response
  end

  test "deliver/1 with 4xx response", %{bypass: bypass, config: config, valid_email: email} do
    errors =
      "{\"errors\":[{\"field\": \"identifier1\", \"message\": \"error message explained\"}]}"

    Bypass.expect(bypass, &Plug.Conn.resp(&1, 400, errors))

    response =
      {:error,
       {400, %{"errors" => [%{"field" => "identifier1", "message" => "error message explained"}]}}}

    assert Sendgrid.deliver(email, config) == response
  end

  test "deliver/1 with 5xx response", %{bypass: bypass, config: config, valid_email: email} do
    Bypass.expect(bypass, fn conn ->
      assert "/mail/send" == conn.request_path
      assert "POST" == conn.method
      Plug.Conn.resp(conn, 500, "")
    end)

    assert Sendgrid.deliver(email, config) == {:error, {500, ""}}
  end

  test "validate_config/1 with valid config", %{config: config} do
    assert Sendgrid.validate_config(config) == :ok
  end

  test "validate_config/1 with invalid config" do
    assert_raise ArgumentError,
                 """
                 expected [:api_key] to be set, got: []
                 """,
                 fn ->
                   Sendgrid.validate_config([])
                 end
  end

  test "deliver/1 with catogories returns :ok", %{bypass: bypass, config: config} do
    email =
      new()
      |> from({"T Stark", "tony.stark@example.com"})
      |> to({"Steve Rogers", "steve.rogers@example.com"})
      |> subject("Hello, Avengers!")
      |> html_body("<h1>Hello</h1>")
      |> text_body("Hello")
      |> put_provider_option(:categories, ["welcome"])

    Bypass.expect(bypass, fn conn ->
      conn = parse(conn)

      body_params = %{
        "from" => %{"name" => "T Stark", "email" => "tony.stark@example.com"},
        "categories" => ["welcome"],
        "personalizations" => [
          %{
            "to" => [%{"name" => "Steve Rogers", "email" => "steve.rogers@example.com"}]
          }
        ],
        "content" => [
          %{"type" => "text/plain", "value" => "Hello"},
          %{"type" => "text/html", "value" => "<h1>Hello</h1>"}
        ],
        "subject" => "Hello, Avengers!"
      }

      assert body_params == conn.body_params
      assert "/mail/send" == conn.request_path
      assert "POST" == conn.method

      respond_with(conn, body: "{\"message\":\"success\"}", id: "123-xyz")
    end)

    assert Sendgrid.deliver(email, config) == {:ok, %{id: "123-xyz"}}
  end

  test "deliver/1 with asm returns :ok", %{bypass: bypass, config: config} do
    email =
      new()
      |> from({"T Stark", "tony.stark@example.com"})
      |> to({"Steve Rogers", "steve.rogers@example.com"})
      |> subject("Hello, Avengers!")
      |> html_body("<h1>Hello</h1>")
      |> text_body("Hello")
      |> put_provider_option(:asm, %{"group_id" => 1, "groups_to_display" => [1, 2, 3]})

    Bypass.expect(bypass, fn conn ->
      conn = parse(conn)

      body_params = %{
        "from" => %{"name" => "T Stark", "email" => "tony.stark@example.com"},
        "asm" => %{
          "group_id" => 1,
          "groups_to_display" => [1, 2, 3]
        },
        "personalizations" => [
          %{
            "to" => [%{"name" => "Steve Rogers", "email" => "steve.rogers@example.com"}]
          }
        ],
        "content" => [
          %{"type" => "text/plain", "value" => "Hello"},
          %{"type" => "text/html", "value" => "<h1>Hello</h1>"}
        ],
        "subject" => "Hello, Avengers!"
      }

      assert body_params == conn.body_params
      assert "/mail/send" == conn.request_path
      assert "POST" == conn.method

      respond_with(conn, body: "{\"message\":\"success\"}", id: "123-xyz")
    end)

    assert Sendgrid.deliver(email, config) == {:ok, %{id: "123-xyz"}}
  end

  test "deliver/1 with custom personalizations returns :ok", %{bypass: bypass, config: config} do
    email =
      new()
      |> from({"T Stark", "tony.stark@example.com"})
      |> subject("Hello, Avengers!")
      |> html_body("<h1>Hello</h1>")
      |> text_body("Hello")
      |> put_provider_option(:personalizations, [
        %{
          to: [%{name: "Steve Rogers", email: "steve.rogers@example.com"}],
          substitutions: %{"-name-" => "Steve Rogers"}
        }
      ])
      |> put_provider_option(:mail_settings, %{sandbox_mode: %{enable: true}})
      |> put_provider_option(:tracking_settings, %{subscription_tracking: %{enable: false}})

    Bypass.expect(bypass, fn conn ->
      conn = parse(conn)

      body_params = %{
        "from" => %{"name" => "T Stark", "email" => "tony.stark@example.com"},
        "personalizations" => [
          %{
            "to" => [%{"name" => "Steve Rogers", "email" => "steve.rogers@example.com"}],
            "substitutions" => %{"-name-" => "Steve Rogers"}
          }
        ],
        "content" => [
          %{"type" => "text/plain", "value" => "Hello"},
          %{"type" => "text/html", "value" => "<h1>Hello</h1>"}
        ],
        "subject" => "Hello, Avengers!",
        "mail_settings" => %{
          "sandbox_mode" => %{
            "enable" => true
          }
        },
        "tracking_settings" => %{
          "subscription_tracking" => %{
            "enable" => false
          }
        }
      }

      assert body_params == conn.body_params
      assert "/mail/send" == conn.request_path
      assert "POST" == conn.method

      respond_with(conn, body: "{\"message\":\"success\"}", id: "123-xyz")
    end)

    assert Sendgrid.deliver(email, config) == {:ok, %{id: "123-xyz"}}
  end

  test "deliver/1 with mail_settings returns :ok", %{bypass: bypass, config: config} do
    email =
      new()
      |> from({"T Stark", "tony.stark@example.com"})
      |> to({"Steve Rogers", "steve.rogers@example.com"})
      |> subject("Hello, Avengers!")
      |> html_body("<h1>Hello</h1>")
      |> text_body("Hello")
      |> put_provider_option(:mail_settings, %{sandbox_mode: %{enable: true}})

    Bypass.expect(bypass, fn conn ->
      conn = parse(conn)

      body_params = %{
        "from" => %{"name" => "T Stark", "email" => "tony.stark@example.com"},
        "personalizations" => [
          %{
            "to" => [%{"name" => "Steve Rogers", "email" => "steve.rogers@example.com"}]
          }
        ],
        "content" => [
          %{"type" => "text/plain", "value" => "Hello"},
          %{"type" => "text/html", "value" => "<h1>Hello</h1>"}
        ],
        "subject" => "Hello, Avengers!",
        "mail_settings" => %{
          "sandbox_mode" => %{
            "enable" => true
          }
        }
      }

      assert body_params == conn.body_params
      assert "/mail/send" == conn.request_path
      assert "POST" == conn.method

      respond_with(conn, body: "{\"message\":\"success\"}", id: "123-xyz")
    end)

    assert Sendgrid.deliver(email, config) == {:ok, %{id: "123-xyz"}}
  end

  test "deliver/1 with tracking_settings returns :ok", %{bypass: bypass, config: config} do
    email =
      new()
      |> from({"T Stark", "tony.stark@example.com"})
      |> to({"Steve Rogers", "steve.rogers@example.com"})
      |> subject("Hello, Avengers!")
      |> html_body("<h1>Hello</h1>")
      |> text_body("Hello")
      |> put_provider_option(:tracking_settings, %{subscription_tracking: %{enable: false}})

    Bypass.expect(bypass, fn conn ->
      conn = parse(conn)

      body_params = %{
        "from" => %{"name" => "T Stark", "email" => "tony.stark@example.com"},
        "personalizations" => [
          %{
            "to" => [%{"name" => "Steve Rogers", "email" => "steve.rogers@example.com"}]
          }
        ],
        "content" => [
          %{"type" => "text/plain", "value" => "Hello"},
          %{"type" => "text/html", "value" => "<h1>Hello</h1>"}
        ],
        "subject" => "Hello, Avengers!",
        "tracking_settings" => %{
          "subscription_tracking" => %{
            "enable" => false
          }
        }
      }

      assert body_params == conn.body_params
      assert "/mail/send" == conn.request_path
      assert "POST" == conn.method

      respond_with(conn, body: "{\"message\":\"success\"}", id: "123-xyz")
    end)

    assert Sendgrid.deliver(email, config) == {:ok, %{id: "123-xyz"}}
  end

  test "deliver/1 with scheduling parameters returns :ok", %{bypass: bypass, config: config} do
    email =
      new()
      |> from({"T Stark", "tony.stark@example.com"})
      |> to({"Steve Rogers", "steve.rogers@example.com"})
      |> subject("Hello, Avengers!")
      |> html_body("<h1>Hello</h1>")
      |> text_body("Hello")
      |> put_provider_option(
        :batch_id,
        "AsdFgHjklQweRTYuIopzXcVBNm0aSDfGHjklmZcVbNMqWert1znmOP2asDFjkl"
      )
      |> put_provider_option(:send_at, 1_617_260_400)

    Bypass.expect(bypass, fn conn ->
      conn = parse(conn)

      body_params = %{
        "from" => %{"name" => "T Stark", "email" => "tony.stark@example.com"},
        "personalizations" => [
          %{
            "to" => [%{"name" => "Steve Rogers", "email" => "steve.rogers@example.com"}]
          }
        ],
        "content" => [
          %{"type" => "text/plain", "value" => "Hello"},
          %{"type" => "text/html", "value" => "<h1>Hello</h1>"}
        ],
        "subject" => "Hello, Avengers!",
        "batch_id" => "AsdFgHjklQweRTYuIopzXcVBNm0aSDfGHjklmZcVbNMqWert1znmOP2asDFjkl",
        "send_at" => 1_617_260_400
      }

      assert body_params == conn.body_params
      assert "/mail/send" == conn.request_path
      assert "POST" == conn.method

      respond_with(conn, body: "{\"message\":\"success\"}", id: "123-xyz")
    end)

    assert Sendgrid.deliver(email, config) == {:ok, %{id: "123-xyz"}}
  end
end
