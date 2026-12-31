defmodule Swoosh.Email.ValidationTest do
  use ExUnit.Case, async: true

  import Swoosh.Email

  alias Swoosh.Adapters.{Gmail, Mua, Sendmail, SMTP}
  alias Swoosh.Adapters.SMTP.Helpers
  alias Swoosh.Attachment

  @payload "v\r\nX-Injected: yes"

  defp base_email do
    new(from: "s@example.com", to: "r@example.com", subject: "x", text_body: "hi")
  end

  defp attached(opts) do
    opts = Keyword.merge([filename: "a.txt", content_type: "text/plain"], opts)
    attachment(base_email(), Attachment.new({:data, "hello"}, opts))
  end

  # None of these can succeed in sending, so an error other than the expected
  # one means the email got past validation.
  defp deliver(SMTP, email),
    do: SMTP.deliver(email, relay: "127.0.0.1", port: 1, retries: 0, no_mx_lookups: true)

  defp deliver(Sendmail, email), do: Sendmail.deliver(email, cmd_path: "/nonexistent")
  defp deliver(Gmail, email), do: Gmail.deliver(email, base_url: "http://127.0.0.1:1")
  defp deliver(Mua, email), do: Mua.deliver(email, relay: "127.0.0.1", port: 1)

  describe "addresses with control characters" do
    for adapter <- [SMTP, Sendmail, Gmail, Mua],
        field <- [:to, :cc, :bcc, :reply_to, :from],
        {label, break} <- [crlf: "\r\n", lf: "\n", cr: "\r", nul: <<0>>] do
      test "#{inspect(adapter)} rejects #{label} in #{field}" do
        address = "a@b.com>#{unquote(break)}RCPT TO:<victim@example.com"
        email = Map.replace!(base_email(), unquote(field), recipients(unquote(field), address))

        assert deliver(unquote(adapter), email) == {:error, {:invalid_address, address}}
      end
    end

    for adapter <- [SMTP, Sendmail] do
      test "#{inspect(adapter)} rejects them in the Sender header" do
        address = "s@example.com>\r\nRCPT TO:<victim@example.com"
        email = header(base_email(), "Sender", address)

        assert deliver(unquote(adapter), email) == {:error, {:invalid_address, address}}
      end
    end

    defp recipients(field, address) when field in [:from, :reply_to], do: {"", address}
    defp recipients(_field, address), do: [{"", address}]
  end

  describe "mimemail adapters" do
    for break <- ["\r\n", "\n", "\r", <<0>>] do
      @break break

      test "reject #{inspect(break)} in content types and header names" do
        value = "text/plain#{@break}X-Injected: yes"
        name = "X-A: b#{@break}X-Injected"

        for {email, reason} <- [
              {attached(content_type: value), {:invalid_attachment, value}},
              {attached(content_type: value, type: :inline), {:invalid_attachment, value}},
              {attached(headers: [{"Content-Type", value}]), {:invalid_header, "Content-Type"}},
              {attached(headers: [{"Content-Disposition", value}]),
               {:invalid_header, "Content-Disposition"}},
              {attached(headers: [{name, "yes"}]), {:invalid_header, name}},
              {header(base_email(), "content-type", value), {:invalid_header, "content-type"}},
              {header(base_email(), "Content-Disposition", value),
               {:invalid_header, "Content-Disposition"}},
              {header(base_email(), name, "yes"), {:invalid_header, name}}
            ] do
          assert Helpers.safe_body(email, []) == {:error, reason}
        end
      end
    end

    test "are also rejected by body/2" do
      email = attached(content_type: "text/plain\nX-Injected: yes")

      assert_raise ArgumentError, ~r/invalid_attachment/, fn -> Helpers.body(email, []) end
    end

    test "return an error instead of exiting on a line break in a domain" do
      email = to(base_email(), "a@b.com\r\n x")

      assert {:error, {:invalid_address, _}} = Helpers.safe_body(email, [])
    end

    test "reject line breaks in address headers set as custom headers" do
      for name <- ["From", "To", "Cc", "Bcc", "Reply-To"],
          break <- ["\r\n", "\n", "\r"],
          value <- [~s("a#{break}X-Injected: yes"@b.com), "a@[b#{break}X-Injected: yes]"] do
        assert {:error, {:invalid_header, ^name}} =
                 base_email() |> header(name, value) |> Helpers.safe_body([])

        assert {:error, {:invalid_header, ^name}} =
                 [headers: [{name, value}]] |> attached() |> Helpers.safe_body([])
      end
    end

    test "accept address headers set as custom headers" do
      email = header(base_email(), "Reply-To", ~s("José" <a@b.com>, c@d.com))

      assert {:ok, body} = Helpers.safe_body(email, [])
      assert body =~ "c@d.com"
    end

    test "keep encoding the values mimemail makes safe" do
      email =
        base_email()
        |> from({"José #{@payload}", "s@example.com"})
        |> subject(@payload)
        |> header("X-Custom", @payload)

      for email <- [
            email,
            attachment(email, attached(filename: @payload).attachments |> hd()),
            attachment(email, attached(type: :inline, cid: @payload).attachments |> hd())
          ] do
        assert {:ok, body} = Helpers.safe_body(email, [])
        refute body =~ ~r/^X-Injected/m
      end
    end

    test "accept content type parameters and tabs" do
      content_type = "text/calendar;\tmethod=REQUEST"

      assert {:ok, body} = Helpers.safe_body(attached(content_type: content_type), [])
      assert body =~ "text/calendar"
    end
  end

  describe "Mail adapters" do
    for adapter <- [Gmail, Mua] do
      test "#{inspect(adapter)} rejects line breaks in anything written to a header" do
        name = "X-A: b\r\nX-Injected"

        for {email, reason} <- [
              {subject(base_email(), @payload), {:invalid_header, "Subject"}},
              {header(base_email(), "X-Custom", @payload), {:invalid_header, "X-Custom"}},
              {header(base_email(), name, "yes"), {:invalid_header, name}},
              {from(base_email(), {@payload, "s@example.com"}), {:invalid_address, @payload}},
              {to(base_email(), {@payload, "r@example.com"}), {:invalid_address, @payload}},
              {attached(content_type: @payload), {:invalid_attachment, @payload}},
              {attached(filename: @payload), {:invalid_attachment, @payload}},
              {attached(type: :inline, cid: @payload), {:invalid_attachment, @payload}}
            ] do
          assert deliver(unquote(adapter), email) == {:error, reason}
        end
      end
    end

    test "check header values that carry parameters" do
      email =
        put_in(base_email().headers["Content-Type"], ["text/plain", {"charset", @payload}])

      assert Mua.deliver(email, []) == {:error, {:invalid_header, "Content-Type"}}
    end

    test "accept an ordinary email" do
      email =
        attached(content_type: "text/calendar; method=REQUEST")
        |> to({"José\tValim", "r@example.com"})
        |> header("X-Custom", "a\tb")

      assert Swoosh.Email.Validation.for_mail(email) == :ok
    end
  end
end
