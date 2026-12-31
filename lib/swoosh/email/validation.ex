defmodule Swoosh.Email.Validation do
  @moduledoc false
  # Rejects values that would break out of an SMTP command or a MIME header.

  alias Swoosh.Email

  # Not allowed in an address or a header name.
  @control_chars Enum.map([127 | Enum.to_list(0..31)], &<<&1>>)
  # Not allowed in a header value. Tabs are legitimate there.
  @line_chars ["\r", "\n", <<0>>]

  # mimemail writes the values of the content headers as they are. In the address
  # headers it encodes display names only, so a quoted local part or a domain
  # literal can carry a line break. It encodes the values of all other headers.
  @unencoded_headers ~w(content-type content-disposition from to cc bcc reply-to)

  @doc """
  Checks an email that is going to be encoded by `:mimemail`.
  """
  def for_mimemail(%Email{} = email) do
    with :ok <- addresses(email),
         :ok <- each(email.headers, &unencoded_header/1) do
      each(email.attachments, fn attachment ->
        with :ok <- attachment_field(attachment.content_type) do
          each(attachment.headers, &unencoded_header/1)
        end
      end)
    end
  end

  @doc """
  Checks an email that is going to be rendered by `Mail`, which encodes none of
  these values when they are ASCII.
  """
  def for_mail(%Email{} = email) do
    with :ok <- addresses(email),
         :ok <- each(recipients(email), &recipient_name/1),
         :ok <- check(email.subject, @line_chars, {:invalid_header, "Subject"}),
         :ok <- each(email.headers, &header/1) do
      each(email.attachments, fn attachment ->
        with :ok <- attachment_field(attachment.content_type),
             :ok <- attachment_field(attachment.filename) do
          attachment_field(attachment.cid)
        end
      end)
    end
  end

  defp addresses(email) do
    addresses =
      Enum.map(recipients(email), fn
        {_name, address} -> address
        address -> address
      end)

    # the SMTP and Sendmail adapters use this header as the envelope sender
    each([email.headers["Sender"] | addresses], fn address ->
      check(address, @control_chars, {:invalid_address, address})
    end)
  end

  defp recipients(%{from: from, reply_to: reply_to, to: to, cc: cc, bcc: bcc}) do
    Enum.flat_map([from, reply_to, to, cc, bcc], &List.wrap/1)
  end

  defp recipient_name({name, _address}),
    do: check(name, @line_chars, {:invalid_address, name})

  defp recipient_name(_address), do: :ok

  defp unencoded_header({name, value}) do
    with :ok <- header_name(name) do
      if String.downcase(name) in @unencoded_headers do
        check(value, @line_chars, {:invalid_header, name})
      else
        :ok
      end
    end
  end

  defp header({name, value}) do
    with :ok <- header_name(name) do
      check(value, @line_chars, {:invalid_header, name})
    end
  end

  defp header_name(name), do: check(name, @control_chars, {:invalid_header, name})

  defp attachment_field(value), do: check(value, @line_chars, {:invalid_attachment, value})

  # `Mail` takes header values with parameters as lists of tuples.
  defp check(value, chars, reason) when is_binary(value) do
    if String.contains?(value, chars), do: {:error, reason}, else: :ok
  end

  defp check(value, chars, reason) when is_list(value),
    do: each(value, &check(&1, chars, reason))

  defp check({key, value}, chars, reason),
    do: check([key, value], chars, reason)

  defp check(_value, _chars, _reason), do: :ok

  defp each(enumerable, fun) do
    Enum.reduce_while(enumerable, :ok, fn item, :ok ->
      case fun.(item) do
        :ok -> {:cont, :ok}
        error -> {:halt, error}
      end
    end)
  end
end
