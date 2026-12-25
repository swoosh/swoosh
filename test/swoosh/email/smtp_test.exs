defmodule Swoosh.Email.SMTPTest do
  use ExUnit.Case, async: true

  alias Swoosh.Adapters.SMTP.Helpers

  import Swoosh.Email

  setup_all do
    valid_email =
      new()
      |> from("tony@stark.com")
      |> to("steve@rogers.com")
      |> subject("Hello, Avengers!")
      |> html_body("<h1>Hello</h1>")
      |> text_body("Hello")

    {:ok, valid_email: valid_email}
  end

  test "simple email", %{valid_email: email} do
    email = email |> html_body(nil)

    assert Helpers.prepare_message(email, []) ==
             {"text", "plain",
              [
                {"Content-Type", "text/plain; charset=\"utf-8\""},
                {"From", "tony@stark.com"},
                {"To", "steve@rogers.com"},
                {"Subject", "Hello, Avengers!"},
                {"MIME-Version", "1.0"}
              ], "Hello"}
  end

  test "simple email without to", %{valid_email: email} do
    email = email |> html_body(nil) |> put_to(nil)

    assert Helpers.prepare_message(email, []) ==
             {"text", "plain",
              [
                {"Content-Type", "text/plain; charset=\"utf-8\""},
                {"From", "tony@stark.com"},
                {"Subject", "Hello, Avengers!"},
                {"MIME-Version", "1.0"}
              ], "Hello"}
  end

  test "simple email with all basic fields", %{valid_email: email} do
    email =
      email
      |> html_body(nil)
      |> to({"Janet Pym", "wasp@avengers.com"})
      |> cc({"Bruce Banner", "hulk@smash.com"})
      |> cc("thor@odinson.com")
      |> bcc({"Clinton Francis Barton", "hawk@eye.com"})
      |> bcc("beast@avengers.com")
      |> reply_to("black@widow.com")
      |> header("X-Custom-ID", "4f034001")
      |> header("X-Feedback-ID", "403f4983b02a")

    assert Helpers.prepare_message(email, []) ==
             {"text", "plain",
              [
                {"Content-Type", "text/plain; charset=\"utf-8\""},
                {"From", "tony@stark.com"},
                {"To", "\"Janet Pym\" <wasp@avengers.com>, steve@rogers.com"},
                {"Cc", "thor@odinson.com, \"Bruce Banner\" <hulk@smash.com>"},
                {"Subject", "Hello, Avengers!"},
                {"Reply-To", "black@widow.com"},
                {"MIME-Version", "1.0"},
                {"X-Custom-ID", "4f034001"},
                {"X-Feedback-ID", "403f4983b02a"}
              ], "Hello"}
  end

  test "simple email with multiple recipients", %{valid_email: email} do
    email = email |> html_body(nil) |> to({"Bruce Banner", "bruce@banner.com"})

    assert Helpers.prepare_message(email, []) ==
             {"text", "plain",
              [
                {"Content-Type", "text/plain; charset=\"utf-8\""},
                {"From", "tony@stark.com"},
                {"To", "\"Bruce Banner\" <bruce@banner.com>, steve@rogers.com"},
                {"Subject", "Hello, Avengers!"},
                {"MIME-Version", "1.0"}
              ], "Hello"}
  end

  test "simple email with multiple cc recipients", %{valid_email: email} do
    email =
      email
      |> html_body(nil)
      |> to({"Bruce Banner", "bruce@banner.com"})
      |> cc("thor@odinson.com")

    assert Helpers.prepare_message(email, []) ==
             {"text", "plain",
              [
                {"Content-Type", "text/plain; charset=\"utf-8\""},
                {"From", "tony@stark.com"},
                {"To", "\"Bruce Banner\" <bruce@banner.com>, steve@rogers.com"},
                {"Cc", "thor@odinson.com"},
                {"Subject", "Hello, Avengers!"},
                {"MIME-Version", "1.0"}
              ], "Hello"}
  end

  test "simple email with quotes and backslashes in the recipient names", %{valid_email: email} do
    email =
      email
      |> html_body(nil)
      |> from({~s|Tony "Iron Man" Stark|, "tony@stark.com"})
      |> to({~s|Steve "Cap" Rogers|, "steve@rogers.com"})
      |> cc({~s|\\Loki\\|, "loki@jotunheim.god"})

    assert Helpers.prepare_message(email, []) ==
             {
               "text",
               "plain",
               [
                 {"Content-Type", "text/plain; charset=\"utf-8\""},
                 {"From", ~s|"Tony \\"Iron Man\\" Stark" <tony@stark.com>|},
                 {"To", ~s|"Steve \\"Cap\\" Rogers" <steve@rogers.com>, steve@rogers.com|},
                 {"Cc", ~s|"\\\\Loki\\\\" <loki@jotunheim.god>|},
                 {"Subject", "Hello, Avengers!"},
                 {"MIME-Version", "1.0"}
               ],
               "Hello"
             }
  end

  test "simple email to recipients with non-ASCII characters domains", %{valid_email: email} do
    email =
      email
      |> html_body(nil)
      |> from({nil, "tony@stärk.com"})
      |> cc({"", "loki@jötunheim.god"})
      |> to({"Steve Rogers", "steve@rœgers.com"})

    assert Helpers.prepare_message(email, []) ==
             {
               "text",
               "plain",
               [
                 {"Content-Type", "text/plain; charset=\"utf-8\""},
                 {"From", "tony@xn--strk-moa.com"},
                 {"To", "\"Steve Rogers\" <steve@xn--rgers-hbb.com>, steve@rogers.com"},
                 {"Cc", "loki@xn--jtunheim-n4a.god"},
                 {"Subject", "Hello, Avengers!"},
                 {"MIME-Version", "1.0"}
               ],
               "Hello"
             }
  end

  test "simple html email", %{valid_email: email} do
    email = email |> text_body(nil)

    assert Helpers.prepare_message(email, []) ==
             {"text", "html",
              [
                {"Content-Type", "text/html; charset=\"utf-8\""},
                {"From", "tony@stark.com"},
                {"To", "steve@rogers.com"},
                {"Subject", "Hello, Avengers!"},
                {"MIME-Version", "1.0"}
              ], "<h1>Hello</h1>"}
  end

  describe "long lines" do
    defp longest_line(email, config \\ []) do
      email
      |> Helpers.body(config)
      |> String.split(~r/\r\n|\n/)
      |> Enum.map(&byte_size/1)
      |> Enum.max()
    end

    test "multipart text with 7bit or 8bit encoding is wrapped", %{valid_email: email} do
      email = text_body(email, String.duplicate("word ", 400))

      for encoding <- ["7bit", "8bit"] do
        assert longest_line(email, transfer_encoding: encoding) <= 998
      end
    end

    test "a single-part body with a 7bit or 8bit header is wrapped", %{valid_email: email} do
      for encoding <- ["7bit", "8bit"] do
        email =
          email
          |> html_body(nil)
          |> text_body(String.duplicate("word ", 400))
          |> header("Content-Transfer-Encoding", encoding)

        assert longest_line(email) <= 998

        {_type, _subtype, headers, _body} = Helpers.prepare_message(email, [])
        assert [{"Content-Transfer-Encoding", "quoted-printable"}] = headers_for(headers)
      end
    end

    test "the default and quoted-printable are left alone", %{valid_email: email} do
      email = text_body(email, String.duplicate("word ", 400))

      assert {"Content-Transfer-Encoding", "quoted-printable"} in part_headers(email, [])

      assert {"Content-Transfer-Encoding", "quoted-printable"} in part_headers(
               email,
               transfer_encoding: "quoted-printable"
             )

      assert {"Content-Transfer-Encoding", "base64"} in part_headers(
               email,
               transfer_encoding: "base64"
             )
    end

    test "7bit is kept when no line is over the limit", %{valid_email: email} do
      email = text_body(email, String.duplicate("a", 998))

      assert {"Content-Transfer-Encoding", "7bit"} in part_headers(email,
               transfer_encoding: "7bit"
             )
    end

    test "a line one byte over the limit is wrapped", %{valid_email: email} do
      email = text_body(email, String.duplicate("a", 999))

      assert {"Content-Transfer-Encoding", "quoted-printable"} in part_headers(
               email,
               transfer_encoding: "7bit"
             )
    end

    defp headers_for(headers),
      do: Enum.filter(headers, fn {name, _value} -> name == "Content-Transfer-Encoding" end)

    defp part_headers(email, config) do
      {"multipart", "alternative", _headers, parts} = Helpers.prepare_message(email, config)

      parts
      |> Enum.find(fn {_type, subtype, _headers, _params, _body} -> subtype == "plain" end)
      |> elem(2)
    end
  end

  test "multipart/alternative email", %{valid_email: email} do
    assert Helpers.prepare_message(email, []) ==
             {"multipart", "alternative",
              [
                {"From", "tony@stark.com"},
                {"To", "steve@rogers.com"},
                {"Subject", "Hello, Avengers!"},
                {"MIME-Version", "1.0"}
              ],
              [
                {"text", "plain",
                 [
                   {"Content-Type", "text/plain; charset=\"utf-8\""},
                   {"Content-Transfer-Encoding", "quoted-printable"}
                 ],
                 %{
                   content_type_params: [{"charset", "utf-8"}],
                   disposition: "inline",
                   disposition_params: []
                 }, "Hello"},
                {"text", "html",
                 [
                   {"Content-Type", "text/html; charset=\"utf-8\""},
                   {"Content-Transfer-Encoding", "quoted-printable"}
                 ],
                 %{
                   content_type_params: [{"charset", "utf-8"}],
                   disposition: "inline",
                   disposition_params: []
                 }, "<h1>Hello</h1>"}
              ]}
  end

  test "multipart/mixed email", %{valid_email: email} do
    email =
      email
      |> attachment(%Swoosh.Attachment{
        content_type: "text/plain",
        data: "this is an attachment",
        filename: "example.txt",
        type: :attachment,
        headers: []
      })

    assert Helpers.prepare_message(email, []) ==
             {"multipart", "mixed",
              [
                {"From", "tony@stark.com"},
                {"To", "steve@rogers.com"},
                {"Subject", "Hello, Avengers!"},
                {"MIME-Version", "1.0"}
              ],
              [
                {"multipart", "alternative", [], %{},
                 [
                   {"text", "plain",
                    [
                      {"Content-Type", "text/plain; charset=\"utf-8\""},
                      {"Content-Transfer-Encoding", "quoted-printable"}
                    ],
                    %{
                      content_type_params: [{"charset", "utf-8"}],
                      disposition: "inline",
                      disposition_params: []
                    }, "Hello"},
                   {"text", "html",
                    [
                      {"Content-Type", "text/html; charset=\"utf-8\""},
                      {"Content-Transfer-Encoding", "quoted-printable"}
                    ],
                    %{
                      content_type_params: [{"charset", "utf-8"}],
                      disposition: "inline",
                      disposition_params: []
                    }, "<h1>Hello</h1>"}
                 ]},
                {"text", "plain", [{"Content-Transfer-Encoding", "base64"}],
                 %{
                   content_type_params: [],
                   disposition: "attachment",
                   disposition_params: [{"filename", "example.txt"}]
                 }, "this is an attachment"}
              ]}
  end

  test "multipart/mixed/related email", %{valid_email: email} do
    email =
      email
      |> attachment(%Swoosh.Attachment{
        content_type: "text/plain",
        data: "this is an attachment",
        filename: "example.txt",
        type: :inline,
        headers: []
      })

    assert Helpers.prepare_message(email, []) ==
             {"multipart", "mixed",
              [
                {"From", "tony@stark.com"},
                {"To", "steve@rogers.com"},
                {"Subject", "Hello, Avengers!"},
                {"MIME-Version", "1.0"}
              ],
              [
                {"multipart", "alternative", [], %{},
                 [
                   {"text", "plain",
                    [
                      {"Content-Type", "text/plain; charset=\"utf-8\""},
                      {"Content-Transfer-Encoding", "quoted-printable"}
                    ],
                    %{
                      content_type_params: [{"charset", "utf-8"}],
                      disposition: "inline",
                      disposition_params: []
                    }, "Hello"},
                   {"multipart", "related", [], %{},
                    [
                      {"text", "html",
                       [
                         {"Content-Type", "text/html; charset=\"utf-8\""},
                         {"Content-Transfer-Encoding", "quoted-printable"}
                       ],
                       %{
                         content_type_params: [{"charset", "utf-8"}],
                         disposition: "inline",
                         disposition_params: []
                       }, "<h1>Hello</h1>"},
                      {"text", "plain",
                       [{"Content-Transfer-Encoding", "base64"}, {"Content-Id", "<example.txt>"}],
                       %{
                         disposition: "inline",
                         disposition_params: [{"filename", "example.txt"}],
                         content_type_params: []
                       }, "this is an attachment"}
                    ]}
                 ]}
              ]}
  end

  test "message includes to and cc, but omits the bcc header according to RFC 5322" do
    email =
      new()
      |> from("from@test.com")
      |> to("to@test.com")
      |> cc("cc@test.com")
      |> bcc("bcc@test.com")

    {_type, _subtype, headers, _parts} = Helpers.prepare_message(email, %{})

    assert {"To", "to@test.com"} in headers
    assert {"Cc", "cc@test.com"} in headers
    refute {"Bcc", "bcc@test.com"} in headers
  end

  test "message/rfc822 attachment uses 8bit encoding per RFC 2046", %{valid_email: email} do
    rfc822_content = """
    From: original@sender.com
    To: original@recipient.com
    Subject: Forwarded message

    This is the original message body.
    """

    email =
      email
      |> attachment(%Swoosh.Attachment{
        content_type: "message/rfc822",
        data: rfc822_content,
        filename: "forwarded.eml",
        type: :attachment,
        headers: []
      })

    {"multipart", "mixed", _headers, [_content_part, attachment_part]} =
      Helpers.prepare_message(email, [])

    {"message", "rfc822", attachment_headers, _params, _content} = attachment_part

    assert {"Content-Transfer-Encoding", "8bit"} in attachment_headers
  end

  test "message/partial attachment uses 7bit encoding per RFC 2046", %{valid_email: email} do
    email =
      email
      |> attachment(%Swoosh.Attachment{
        content_type: "message/partial",
        data: "partial message content",
        filename: "partial.eml",
        type: :attachment,
        headers: []
      })

    {"multipart", "mixed", _headers, [_content_part, attachment_part]} =
      Helpers.prepare_message(email, [])

    {"message", "partial", attachment_headers, _params, _content} = attachment_part

    assert {"Content-Transfer-Encoding", "7bit"} in attachment_headers
  end

  test "calendar attachment gets the method in the content type parameters", %{valid_email: email} do
    for method <- ~w(PUBLISH REQUEST REPLY ADD CANCEL REFRESH COUNTER DECLINECOUNTER) do
      data = """
      BEGIN:VCALENDAR
      PRODID:-//Example/ExampleCalendarClient//EN
      METHOD:#{method}
      VERSION:2.0
      BEGIN:VEVENT
      ORGANIZER:mailto:tony@stark.com
      ATTENDEE;ROLE=CHAIR;PARTSTAT=ACCEPTED:mailto:tony@stark.com
      ATTENDEE;RSVP=YES:mailto:steve@rogers.com
      DTSTAMP:20150611T190000Z
      DTSTART:20150701T210000Z
      DTEND:20150701T230000Z
      SUMMARY:Avengers Meeting
      DESCRIPTION:Let's talk about the newest threats.
      UID:calsvr.example.com-873970198738777
      ATTACH:ftp://ftp.stark.example.com/pub/docs/ultron.doc
      STATUS:CONFIRMED
      END:VEVENT
      END:VCALENDAR
      """

      email =
        attachment(email, %Swoosh.Attachment{
          content_type: "text/calendar",
          data: data,
          filename: "calendar.ics",
          type: :attachment,
          headers: []
        })

      assert Helpers.prepare_message(email, []) ==
               {"multipart", "mixed",
                [
                  {"From", "tony@stark.com"},
                  {"To", "steve@rogers.com"},
                  {"Subject", "Hello, Avengers!"},
                  {"MIME-Version", "1.0"}
                ],
                [
                  {"multipart", "alternative", [], %{},
                   [
                     {"text", "plain",
                      [
                        {"Content-Type", "text/plain; charset=\"utf-8\""},
                        {"Content-Transfer-Encoding", "quoted-printable"}
                      ],
                      %{
                        content_type_params: [{"charset", "utf-8"}],
                        disposition: "inline",
                        disposition_params: []
                      }, "Hello"},
                     {"text", "html",
                      [
                        {"Content-Type", "text/html; charset=\"utf-8\""},
                        {"Content-Transfer-Encoding", "quoted-printable"}
                      ],
                      %{
                        content_type_params: [{"charset", "utf-8"}],
                        disposition: "inline",
                        disposition_params: []
                      }, "<h1>Hello</h1>"}
                   ]},
                  {"text", "calendar", [{"Content-Transfer-Encoding", "base64"}],
                   %{
                     content_type_params: [{"method", method}],
                     disposition: "attachment",
                     disposition_params: [{"filename", "calendar.ics"}]
                   }, data}
                ]}
    end
  end
end
