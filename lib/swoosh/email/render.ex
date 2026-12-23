defmodule Swoosh.Email.Render do
  @moduledoc false

  def render_recipient(nil), do: ""
  def render_recipient({nil, address}), do: puny_encode(address)
  def render_recipient({"", address}), do: puny_encode(address)
  def render_recipient([]), do: ""
  def render_recipient("TEMPLATE"), do: "TEMPLATE"

  def render_recipient({name, address}) do
    name =
      name
      |> String.replace("\\", "\\\\")
      |> String.replace("\"", "\\\"")

    ~s("#{name}" <#{puny_encode(address)}>)
  end

  def render_recipient(list) when is_list(list) do
    list
    |> Enum.map_join(", ", &render_recipient/1)
  end

  defp puny_encode(email) do
    case String.split(email, "@") do
      [local, domain] ->
        # :idna exits on ASCII text that is fine here, such as "[192.0.2.1]" or "example.com>".
        # Control characters still go to :idna, which rejects them.
        if Regex.match?(~r/\A[\x20-\x7E]*\z/, domain) do
          email
        else
          encoded_domain = :idna.utf8_to_ascii(domain)
          Enum.join([local, encoded_domain], "@")
        end

      _ ->
        email
    end
  end
end
