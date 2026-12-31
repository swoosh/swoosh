if Code.ensure_loaded?(Plug) do
  defmodule Plug.Swoosh.MailboxPreview do
    @moduledoc """
    Plug that serves pages useful for previewing emails in development.

    - `:csp_nonce_assign_key` - a map of keys to assign to the conn.assigns.
      - `:script` - the key to assign the script CSP nonce to
      - `:style` - the key to assign the style CSP nonce to

    ## Examples

        # in a Phoenix router
        defmodule Sample.Router do
          scope "/dev" do
            pipe_through [:browser]
            forward "/mailbox", Plug.Swoosh.MailboxPreview,
              csp_nonce_assign_key: %{script: :script_csp_nonce, style: :style_csp_nonce}
          end
        end
    """

    use Plug.Router
    use Plug.ErrorHandler

    alias Swoosh.Email.Render
    alias Swoosh.Adapters.Local.Storage.Memory

    import Plug.HTML, only: [html_escape: 1]

    require EEx

    EEx.function_from_file(
      :defp,
      :template,
      "lib/plug/templates/mailbox_viewer/index.html.eex",
      [:assigns]
    )

    def call(conn, opts) do
      csp_nonce_assign_key =
        opts
        |> Access.get(:csp_nonce_assign_key, [])
        |> Enum.into(%{script: :script_csp_nonce, style: :style_csp_nonce})

      conn =
        conn
        |> assign(:base_path, Path.join(["/" | conn.script_name]))
        |> assign(:storage_driver, opts[:storage_driver] || Memory)
        |> put_private(:csp_nonce_assign_key, csp_nonce_assign_key)

      super(conn, opts)
    end

    plug Plug.Static,
      at: "/assets",
      from: {:swoosh, "priv/static/assets/"}

    plug :match
    plug :dispatch

    post "/clear" do
      conn.assigns.storage_driver.delete_all()
      redir(conn, conn.assigns.base_path)
    end

    get "/json" do
      emails = Enum.map(conn.assigns.storage_driver.all(), &render_email_json/1)
      response = Swoosh.json_library().encode_to_iodata!(%{data: emails})

      conn
      |> put_resp_content_type("application/json")
      |> send_resp(200, response)
    end

    get "/" do
      case conn.assigns.storage_driver.all() do
        [%Swoosh.Email{headers: %{"Message-ID" => id}} | _] ->
          redir(conn, Path.join(conn.assigns.base_path, id))

        emails ->
          conn
          |> put_resp_content_type("text/html")
          |> send_resp(200, template(emails: emails, email: nil, conn: conn))
      end
    end

    get "/:id/html" do
      email = conn.assigns.storage_driver.get(id)

      conn
      |> put_resp_content_type("text/html")
      |> send_resp(200, email |> replace_inline_references() |> default_links_to_top(email))
    end

    get "/:id/attachments/:index" do
      index = String.to_integer(index)

      id
      |> conn.assigns.storage_driver.get()
      |> case do
        %{attachments: attachments} when length(attachments) > index ->
          attachments
          |> Enum.at(index)
          |> case do
            %{data: data, content_type: content_type, filename: filename} when not is_nil(data) ->
              conn
              |> put_resp_content_type(content_type)
              |> put_resp_header("content-disposition", content_disposition(filename))
              |> send_resp(200, data)

            %{path: path, content_type: content_type, filename: filename} when not is_nil(path) ->
              conn
              |> put_resp_content_type(content_type)
              |> put_resp_header("content-disposition", content_disposition(filename))
              |> send_resp(200, File.read!(path))

            _ ->
              conn
              |> put_resp_content_type("text/html")
              |> send_resp(500, "Attachment cannot be displayed")
          end

        _ ->
          conn
          |> put_resp_content_type("text/html")
          |> send_resp(404, "Attachment Not Found")
      end
    end

    get "/:id" do
      emails = conn.assigns.storage_driver.all()
      email = conn.assigns.storage_driver.get(id)

      conn
      |> put_resp_content_type("text/html")
      |> send_resp(200, template(emails: emails, email: email, conn: conn))
    end

    defp render_email_json(email) do
      %{
        subject: email.subject,
        from: Render.render_recipient(email.from),
        to: Enum.map(email.to, &Render.render_recipient/1),
        cc: Enum.map(email.cc, &Render.render_recipient/1),
        bcc: Enum.map(email.bcc, &Render.render_recipient/1),
        reply_to: Render.render_recipient(email.reply_to),
        sent_at: Map.get(email.private, :sent_at),
        text_body: email.text_body,
        html_body: email.html_body,
        headers: email.headers,
        provider_options:
          Enum.map(email.provider_options, fn {k, v} -> %{key: k, value: inspect(v)} end),
        attachments: Enum.map(email.attachments, &render_attachment_json/1)
      }
    end

    defp render_attachment_json(attachment) do
      %{
        filename: attachment.filename,
        content_type: attachment.content_type,
        path: attachment.path,
        type: attachment.type,
        headers: Map.new(attachment.headers)
      }
    end

    defp to_absolute_url(conn, path) do
      Path.join(conn.assigns.base_path, path)
    end

    defp content_disposition(filename) do
      filename = if is_binary(filename), do: filename, else: "attachment"
      "attachment; filename*=UTF-8''" <> URI.encode(filename, &URI.char_unreserved?/1)
    end

    defp csp_nonce(conn, type) when type in [:script, :style] do
      csp_nonce_assign_key = conn.private.csp_nonce_assign_key[type]
      conn.assigns[csp_nonce_assign_key]
    end

    defp render_recipient(recipient) do
      case Render.render_recipient(recipient) do
        "" -> "n/a"
        recipient -> Plug.HTML.html_escape(recipient)
      end
    end

    defp render_value(value) when value == "", do: "n/a"

    defp render_value(value), do: Plug.HTML.html_escape(value)

    defp render_email_name(%{from: {name, _email_address}}), do: render_value(name)
    defp render_email_name(%{from: "TEMPLATE"}), do: "TEMPLATE"

    defp replace_inline_references(%{html_body: nil, text_body: text_body}) do
      text_body
    end

    defp replace_inline_references(%{html_body: html_body, attachments: attachments}) do
      ~r/"cid:([^"]*)"/
      |> Regex.scan(html_body)
      # Longest first, so that replacing "cid:img" doesn't also hit "cid:img 2".
      # The lookahead below does the same for "cid:img1" and "cid:img10"
      |> Enum.sort_by(fn [_, ref] -> byte_size(ref) end, :desc)
      |> Enum.reduce(html_body, fn [_, ref], body ->
        # Adapters only send a content ID for inline attachments
        with index when is_integer(index) <-
               Enum.find_index(
                 attachments,
                 &(&1.type == :inline and (&1.cid || &1.filename) == ref)
               ) do
          String.replace(body, ~r/cid:#{Regex.escape(ref)}(?![\w.@-])/, "attachments/#{index}")
        else
          nil -> body
        end
      end)
    end

    # The email is rendered in an iframe. A `<base target="_top">` makes links,
    # forms and image maps without their own `target` open outside of it. It is
    # placed inside `<head>` (not before the doctype) to keep standards mode.
    defp default_links_to_top(body, %{html_body: nil}), do: body

    defp default_links_to_top(body, _email) do
      base = ~s(<base target="_top">)

      cond do
        match = Regex.run(~r/<head(?:\s[^>]*)?>/i, body, return: :index) ->
          [{start, len}] = match
          {before, rest} = String.split_at(body, start + len)
          before <> base <> rest

        match = Regex.run(~r/<html(?:\s[^>]*)?>/i, body, return: :index) ->
          [{start, len}] = match
          {before, rest} = String.split_at(body, start + len)
          before <> "<head>" <> base <> "</head>" <> rest

        true ->
          base <> body
      end
    end

    defp redir(conn, location) do
      conn
      |> put_resp_header("location", location)
      |> put_resp_content_type("text/html")
      |> send_resp(
        302,
        "<html><body>You are being <a href=\"#{location}\">redirected</a>.</body></html>"
      )
    end
  end
end
