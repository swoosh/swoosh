defmodule Swoosh.TestAssertionsTest do
  use ExUnit.Case, async: true

  import Swoosh.Email
  import Swoosh.TestAssertions

  @prefix "Hello"

  defp deliver(%Swoosh.Email{} = email) do
    {:ok, _} = Swoosh.Adapters.Test.deliver(email, nil)
    email
  end

  defp deliver_many([%Swoosh.Email{} | _] = emails) do
    {:ok, _} = Swoosh.Adapters.Test.deliver_many(emails, nil)
    emails
  end

  test "verification is disabled by default" do
    deliver(new())
    assert is_nil(Swoosh.Adapters.Test.verification_counter())
  end

  describe "verify_on_exit!/1" do
    setup :verify_on_exit!

    test "passes without deliveries" do
      assert :ok = verify_emails!()
    end

    test "repeated setup preserves pending deliveries" do
      deliver(new())
      verify_on_exit!(%{})
      assert_raise ExUnit.AssertionError, ~r/1 unasserted email/, fn -> verify_emails!() end
      assert_email_sent()
    end

    test "asserting an uncounted batch cannot mask a later delivery" do
      send(self(), {:emails, [new(), new()]})
      assert_emails_sent()
      deliver(new())
      assert_raise ExUnit.AssertionError, ~r/1 unasserted email/, fn -> verify_emails!() end
      assert_email_sent()
    end

    test "detects a delivery before any assertions" do
      deliver(new())
      assert_raise ExUnit.AssertionError, ~r/1 unasserted email/, fn -> verify_emails!() end
      assert_email_sent()
    end

    test "a failed assertion leaves the delivery outstanding" do
      email = deliver(new(subject: "Hello"))
      assert_raise ExUnit.AssertionError, fn -> assert_email_sent(subject: "Goodbye") end
      assert_raise ExUnit.AssertionError, ~r/1 unasserted email/, fn -> verify_emails!() end

      # Restore the message consumed by the failed assertion without another delivery.
      send(self(), {:email, email})
      assert_email_sent(email)
    end

    test "counts identical deliveries separately" do
      email = deliver(new())
      deliver(email)
      assert {:email, ^email} = assert_email_sent(email)
      assert_raise ExUnit.AssertionError, ~r/1 unasserted email/, fn -> verify_emails!() end
      assert_email_sent(email)
    end

    test "teardown accepts fully asserted deliveries and batches" do
      email = deliver(new(subject: "Hello"))
      deliver(email)
      assert :ok = assert_email_sent(subject: "Hello")
      assert :matched = assert_email_sent(fn ^email -> :matched end)

      emails = deliver_many([email, email])
      assert {:emails, ^emails} = assert_emails_sent(emails)
    end

    test "counts individual emails in an additional batch" do
      deliver_many([new(), new()])
      deliver_many([new(), new(), new()])
      assert :ok = assert_emails_sent([%{}, %{}])
      assert_raise ExUnit.AssertionError, ~r/3 unasserted emails/, fn -> verify_emails!() end
      assert {:emails, [_, _, _]} = assert_emails_sent()
    end

    test "tracks an awaited task independently of its own assertions" do
      Task.async(fn ->
        Swoosh.Adapters.Test.start_verification()
        deliver(new())
        assert_email_sent()
        assert :ok = verify_emails!()
      end)
      |> Task.await()

      assert_raise ExUnit.AssertionError, ~r/1 unasserted email/, fn -> verify_emails!() end
      assert_email_sent()
    end

    test "ignores simulated failures" do
      Swoosh.Adapters.Test.fail_next_delivery(:timeout, 2)
      assert {:error, :timeout} = Swoosh.Adapters.Test.deliver(new(), [])
      assert {:error, :timeout} = Swoosh.Adapters.Test.deliver_many([new(), new()], [])
      assert :ok = verify_emails!()
    end
  end

  describe "verify_on_exit!/1 known gaps (expected to fail until fixed)" do
    test "an uncounted earlier delivery cannot mask a counted unasserted one" do
      # e.g. an earlier `setup` delivers before verify_on_exit! runs
      deliver(new(subject: "A"))
      verify_on_exit!(%{})
      deliver(new(subject: "B"))

      # Takes the oldest message (A, uncounted) but decrements B's pending count.
      assert {:email, %{subject: "A"}} = assert_email_sent()

      # B was never asserted, so verification must still fail.
      assert_raise ExUnit.AssertionError, ~r/1 unasserted email/, fn -> verify_emails!() end
      assert {:email, %{subject: "B"}} = assert_email_sent()
    end

    test "emails asserted in a delivering task do not leave the test process outstanding" do
      verify_on_exit!(%{})

      Task.async(fn ->
        deliver(new())
        # The task receives its own copy and asserts it.
        assert_email_sent()
      end)
      |> Task.await()

      # The test process was also a recipient ($callers) and its counter was
      # incremented, but nothing ever decrements it for the task's assertion.
      assert :ok = verify_emails!()
      assert_email_sent()
    end
  end

  describe "when a single email is sent" do
    setup do
      email =
        new()
        |> from("tony.stark@example.com")
        |> reply_to("bruce.banner@example.com")
        |> to(["steve.rogers@example.com", "bruce.banner@example.com"])
        |> cc(["natasha.romanoff@example.com", "stephen.strange@example.com"])
        |> bcc("loki.odinson@example.com")
        |> header("Avengers", "Assemble")
        |> subject("Hello, Avengers!")
        |> html_body("some html")
        |> text_body("some text")
        |> deliver()

      {:ok, email: email}
    end

    test "assert any email sent" do
      assert_email_sent()
    end

    test "assert any email sent with no emails sent" do
      receive do
        _ -> nil
      end

      assert_raise ExUnit.AssertionError, fn ->
        assert_email_sent()
      end
    end

    test "assert email sent with correct email", %{email: email} do
      assert_email_sent(email)
    end

    test "assert email sent with some content matched by a regex" do
      assert_email_sent(
        subject: ~r/Avengers/,
        text_body: ~r/some text/,
        html_body: ~r/html$/
      )
    end

    test "assert email sent with specific params" do
      assert_email_sent(
        subject: "Hello, Avengers!",
        to: "steve.rogers@example.com"
      )
    end

    test "assert email sent with specific to (list)" do
      assert_email_sent(to: ["steve.rogers@example.com", "bruce.banner@example.com"])
    end

    test "assert email sent with condition" do
      assert_email_sent(fn email ->
        length(email.cc) == 2
      end)
    end

    test "assert email sent with wrong subject" do
      assert_raise ExUnit.AssertionError, fn ->
        assert_email_sent(subject: "Hello, X-Men!")
      end
    end

    test "assert email sent with wrong from" do
      assert_raise ExUnit.AssertionError, fn ->
        assert_email_sent(from: "thor.odinson@example.com")
      end
    end

    test "assert email sent with wrong to" do
      assert_raise ExUnit.AssertionError, fn ->
        assert_email_sent(to: "loki.odinson@example.com")
      end
    end

    test "assert email sent with wrong to (list)" do
      assert_raise ExUnit.AssertionError, fn ->
        assert_email_sent(to: ["steve.rogers@example.com"])
      end
    end

    test "assert email sent with wrong cc" do
      assert_raise ExUnit.AssertionError, fn ->
        assert_email_sent(cc: "bruce.banner@example.com")
      end
    end

    test "assert email sent with wrong bcc" do
      assert_raise ExUnit.AssertionError, fn ->
        assert_email_sent(bcc: "bruce.banner@example.com")
      end
    end

    test "assert email sent with wrong header" do
      assert_raise ExUnit.AssertionError, fn ->
        assert_email_sent(headers: %{"Revengers" => "Gather"})
      end
    end

    test "assert email sent with wrong email", %{email: email} do
      assert_raise ExUnit.AssertionError, fn ->
        assert_email_sent(email |> subject("Wrong"))
      end
    end

    test "assert email sent with wrong condition" do
      assert_raise ExUnit.AssertionError, fn ->
        assert_email_sent(fn email ->
          email.to == "loki.odinson@example.com"
        end)
      end
    end

    test "assert email not sent with unexpected email" do
      unexpected_email = new() |> subject("Testing Avenger")
      assert_email_not_sent(unexpected_email)
    end

    test "assert email not sent with expected email", %{email: email} do
      message =
        "Unexpectedly received message {:email, #{inspect(email)}} (which matched {:email, ^email})"

      try do
        assert_email_not_sent(email)
      rescue
        error in [ExUnit.AssertionError] ->
          assert message, error.message
      end
    end

    test "assert no email sent" do
      receive do
        _ -> nil
      end

      assert_no_email_sent()
    end

    test "assert no email sent with email sent" do
      assert_raise ExUnit.AssertionError, fn ->
        assert_no_email_sent()
      end
    end

    test "assert no email sent when sending an email", %{email: email} do
      message =
        "Unexpectedly received message {:email, #{inspect(email)} (which matched {:email, _})"

      try do
        assert_no_email_sent()
      rescue
        error in [ExUnit.AssertionError] ->
          assert message, error.message
      end
    end

    test "refute email sent" do
      receive do
        _ -> nil
      end

      refute_email_sent()
    end

    test "refute email sent with email sent" do
      assert_raise ExUnit.AssertionError, fn ->
        refute_email_sent()
      end
    end

    test "refute email sent with unexpected email" do
      unexpected_email = new() |> subject("Testing Avenger")
      refute_email_sent(^unexpected_email)
    end

    test "refute email sent with expected email", %{email: email} do
      message =
        "Unexpectedly received message {:email, #{inspect(email)}} (which matched {:email, ^email})"

      try do
        refute_email_sent(^email)
      rescue
        error in [ExUnit.AssertionError] ->
          assert message, error.message
      end
    end

    test "refute email sent with specific params" do
      refute_email_sent(
        subject: "Good bye, Avengers!",
        to: "steve.rogers@example.com"
      )
    end

    test "refute email sent with interpolated params" do
      user = %{name: "Avenger"}

      refute_email_sent(
        subject: "some issue for #{Integer.to_string(3)}",
        text_body: "some issue for #{user.name}",
        to: "loki.odinson@example.com"
      )
    end

    test "refute email sent with matching interpolated params" do
      assert_raise ExUnit.AssertionError, fn ->
        refute_email_sent(subject: "Hello,#{String.trim(" Avengers!", "!")}!")
      end
    end

    test "refute email sent with pinned params" do
      other_subject = "Good bye, Avengers!"
      subject = "Hello, Avengers!"

      refute_email_sent(subject: ^other_subject)

      assert_raise ExUnit.AssertionError, fn ->
        refute_email_sent(subject: ^subject)
      end
    end

    test "refute email sent with a wildcard param" do
      assert_raise ExUnit.AssertionError, fn ->
        refute_email_sent(subject: _)
      end
    end

    test "refute email sent with a prefix pattern param" do
      refute_email_sent(subject: "Good bye" <> _)

      assert_raise ExUnit.AssertionError, fn ->
        refute_email_sent(subject: "Hello" <> _)
      end
    end

    test "refute email sent matches map params as a subset" do
      new() |> header("Avengers", "Assemble") |> header("Revengers", "Gather") |> deliver()

      assert_raise ExUnit.AssertionError, fn ->
        refute_email_sent(headers: %{"Revengers" => "Gather"})
      end
    end

    test "refute email sent with a literal sigil prefix pattern" do
      assert_raise ExUnit.AssertionError, fn ->
        refute_email_sent(subject: ~s(Hello) <> _)
      end
    end

    test "refute email sent preserves a variable pattern expanded by a macro" do
      subject = "Other"

      assert_raise ExUnit.AssertionError, fn ->
        refute_email_sent(subject: var!(subject))
      end

      assert subject == "Other"
    end

    test "refute email sent with a function call inside a binary" do
      assert_raise ExUnit.AssertionError, fn ->
        refute_email_sent(subject: <<String.trim(" Hello, Avengers! ")::binary>>)
      end
    end

    test "refute email sent with a module attribute prefix pattern" do
      assert_raise ExUnit.AssertionError, fn ->
        refute_email_sent(subject: @prefix <> _)
      end
    end

    test "refute email sent with a function call prefix" do
      assert_raise ExUnit.AssertionError, fn ->
        refute_email_sent(subject: String.trim(" Hello, Avengers ") <> "!")
      end
    end

    test "refute email sent matches partial headers with a literal sigil prefix" do
      new() |> header("Avengers", "Assemble") |> header("Revengers", "Gather") |> deliver()

      assert_raise ExUnit.AssertionError, fn ->
        refute_email_sent(headers: %{"Avengers" => ~s(Assemble) <> _})
      end
    end

    test "refute email sent with pins and wildcards inside map params" do
      value = "Assemble"

      assert_raise ExUnit.AssertionError, fn ->
        refute_email_sent(headers: %{"Avengers" => ^value})
      end

      new() |> header("Revengers", "Gather") |> deliver()

      assert_raise ExUnit.AssertionError, fn ->
        refute_email_sent(headers: %{"Revengers" => _})
      end
    end

    test "refute email sent matches partial assigns with a negative number" do
      new() |> assign(:offset, -1) |> assign(:name, "Bruce") |> deliver()

      assert_raise ExUnit.AssertionError, fn ->
        refute_email_sent(assigns: %{offset: -1})
      end
    end

    test "refute email sent matches partial headers with a literal sigil" do
      new() |> header("Avengers", "Assemble") |> header("Revengers", "Gather") |> deliver()

      assert_raise ExUnit.AssertionError, fn ->
        refute_email_sent(headers: %{"Avengers" => ~s(Assemble)})
      end
    end

    test "refute email sent matches partial headers with an interpolated value" do
      name = "semble"
      new() |> header("Avengers", "Assemble") |> header("Revengers", "Gather") |> deliver()

      assert_raise ExUnit.AssertionError, fn ->
        refute_email_sent(headers: %{"Avengers" => "As#{name}"})
      end
    end

    for field <- [:from, :reply_to, :to, :cc, :bcc] do
      test "refute email sent supports pins and wildcards on #{field}" do
        sent = "tony.stark@example.com"
        other = "nobody@example.com"

        new()
        |> from(sent)
        |> reply_to(sent)
        |> to(sent)
        |> cc(sent)
        |> bcc(sent)
        |> deliver()

        refute_email_sent([{unquote(field), ^other}])

        assert_raise ExUnit.AssertionError, fn ->
          refute_email_sent([{unquote(field), ^sent}])
        end

        assert_raise ExUnit.AssertionError, fn ->
          refute_email_sent([{unquote(field), _}])
        end
      end
    end

    test "refute email sent with interpolated and pattern params together" do
      name = "Avengers"
      value = "Assemble"

      assert_raise ExUnit.AssertionError, fn ->
        refute_email_sent(
          from: "tony.stark@example.com",
          subject: "Hello, #{name}!",
          headers: %{"Avengers" => ^value}
        )
      end
    end

    test "refute email sent with expected params" do
      assert_raise ExUnit.AssertionError, fn ->
        refute_email_sent(
          subject: "Hello, Avengers!",
          to: ["steve.rogers@example.com", "bruce.banner@example.com"]
        )
      end
    end

    test "refute email sent with specific from" do
      refute_email_sent(from: "steve.rogers@example.com")
    end

    test "refute email sent with expected from" do
      assert_raise ExUnit.AssertionError, fn ->
        refute_email_sent(from: "tony.stark@example.com")
      end
    end

    test "refute email sent with specific reply to" do
      refute_email_sent(reply_to: "steve.rogers@example.com")
    end

    test "refute email sent with expected reply to" do
      assert_raise ExUnit.AssertionError, fn ->
        refute_email_sent(reply_to: "bruce.banner@example.com")
      end
    end

    test "refute email sent with specific to" do
      refute_email_sent(to: "steve.rogers@example.com")
    end

    test "refute email sent with specific to (list)" do
      refute_email_sent(to: ["steve.rogers@example.com"])
    end

    test "refute email sent with expected to" do
      assert_email_sent(to: ["steve.rogers@example.com", "bruce.banner@example.com"])

      deliver(new(to: "steve.rogers@example.com"))

      assert_raise ExUnit.AssertionError, fn ->
        refute_email_sent(to: "steve.rogers@example.com")
      end
    end

    test "refute email sent with expected to (list)" do
      assert_raise ExUnit.AssertionError, fn ->
        refute_email_sent(to: ["steve.rogers@example.com", "bruce.banner@example.com"])
      end
    end

    test "refute email sent with specific cc" do
      refute_email_sent(cc: "natasha.romanoff@example.com")
    end

    test "refute email sent with specific cc (list)" do
      refute_email_sent(cc: ["natasha.romanoff@example.com"])
    end

    test "refute email sent with expected cc" do
      assert_email_sent(cc: ["natasha.romanoff@example.com", "stephen.strange@example.com"])

      deliver(new(cc: "natasha.romanoff@example.com"))

      assert_raise ExUnit.AssertionError, fn ->
        refute_email_sent(cc: "natasha.romanoff@example.com")
      end
    end

    test "refute email sent with expected cc (list)" do
      assert_raise ExUnit.AssertionError, fn ->
        refute_email_sent(cc: ["natasha.romanoff@example.com", "stephen.strange@example.com"])
      end
    end

    test "refute email sent with specific bcc" do
      refute_email_sent(bcc: "steve.rogers@example.com")
    end

    test "refute email sent with specific bcc (list)" do
      refute_email_sent(bcc: ["steve.rogers@example.com"])
    end

    test "refute email sent with expected bcc" do
      assert_raise ExUnit.AssertionError, fn ->
        refute_email_sent(bcc: "loki.odinson@example.com")
      end
    end

    test "refute email sent with expected bcc (list)" do
      assert_raise ExUnit.AssertionError, fn ->
        refute_email_sent(bcc: ["loki.odinson@example.com"])
      end
    end

    test "refute email sent with specific header" do
      refute_email_sent(headers: %{"Revengers" => "Gather"})
    end

    test "refute email sent with expected header" do
      assert_raise ExUnit.AssertionError, fn ->
        refute_email_sent(headers: %{"Avengers" => "Assemble"})
      end
    end

    test "refute email sent with specific subject" do
      refute_email_sent(subject: "Hello, League!")
    end

    test "refute email sent with expected subject" do
      assert_raise ExUnit.AssertionError, fn ->
        refute_email_sent(subject: "Hello, Avengers!")
      end
    end

    test "refute email sent with specific text body" do
      refute_email_sent(text_body: "some html")
    end

    test "refute email sent with expected text body" do
      assert_raise ExUnit.AssertionError, fn ->
        refute_email_sent(text_body: "some text")
      end
    end

    test "refute email sent with specific html body" do
      refute_email_sent(html_body: "some text")
    end

    test "refute email sent with expected html body" do
      assert_raise ExUnit.AssertionError, fn ->
        refute_email_sent(html_body: "some html")
      end
    end
  end

  describe "when multiple emails are sent" do
    setup do
      emails =
        Enum.map(1..2, fn number ->
          new()
          |> from("tony.stark#{number}@example.com")
          |> reply_to("bruce.banner#{number}@example.com")
          |> to(["steve.rogers#{number}@example.com", "bruce.banner#{number}@example.com"])
          |> cc(["natasha.romanoff#{number}@example.com", "stephen.strange#{number}@example.com"])
          |> bcc("loki.odinson#{number}@example.com")
          |> header("Avengers", "Assemble")
          |> subject("Hello, Avengers!")
          |> html_body("some html")
          |> text_body("some text")
        end)

      deliver_many(emails)

      {:ok, emails: emails}
    end

    test "assert multiple emails were sent" do
      assert_emails_sent()
    end

    test "assert multiple emails sent with no emails sent" do
      receive do
        _ -> nil
      end

      assert_raise ExUnit.AssertionError, fn ->
        assert_emails_sent()
      end
    end

    test "assert list of emails was sent with correct list", %{emails: emails} do
      assert_emails_sent(emails)
    end

    test "assert list of emails was sent with specific params" do
      assert_emails_sent([
        %{
          subject: "Hello, Avengers!",
          to: ["steve.rogers1@example.com", "bruce.banner1@example.com"]
        },
        %{
          subject: "Hello, Avengers!",
          to: ["steve.rogers2@example.com", "bruce.banner2@example.com"]
        }
      ])
    end

    test "assert_no_email_sent catches emails from deliver_many" do
      assert_raise ExUnit.AssertionError, fn ->
        assert_no_email_sent()
      end
    end

    test "refute_emails_sent catches emails from deliver_many" do
      assert_raise ExUnit.AssertionError, fn ->
        refute_emails_sent()
      end
    end
  end
end
