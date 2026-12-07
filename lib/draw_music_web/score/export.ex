defmodule DrawMusicWeb.Score.Export do
  @moduledoc """
  A version as a standalone SVG document for printing or sharing: page
  layout, black on white, with the title, what it is scored for ("for
  Flute and Piano", left out for the solo grand piano) and the credits
  above the music, and Bravura embedded, so it renders the same without
  the font installed.

  Units are staff spaces; the document is sized in millimetres at 1.75 mm
  per staff space.
  """

  use Phoenix.Component

  import DrawMusicWeb.ScoreComponents, only: [systems: 1, page_width: 0]

  alias DrawMusic.Engraving.Layout
  alias DrawMusic.Library.{Arrangement, Composition, Key, Version}
  alias DrawMusic.Music.Context
  alias Phoenix.HTML.Safe

  @font_path Path.expand("../../../priv/static/fonts/Bravura.woff2", __DIR__)
  @external_resource @font_path
  # HEEx does not interpolate inside <style>, so the whole element is
  # injected as markup. Its only content is our own font.
  @font_style "<style>@font-face{font-family:Bravura;src:url(data:font/woff2;base64,#{@font_path |> File.read!() |> Base.encode64()}) format(\"woff2\")}</style>"

  @mm_per_space 1.75
  @margin 6
  @title_size 3.2
  @subtitle_size 2
  @scored_for_size 1.8
  @credit_size 1.6
  # Vertical gaps, in staff spaces.
  @subtitle_gap 1
  @subtitle_drop 0.5
  @scored_for_gap 1
  @credit_leading 0.6
  @credit_raise 2
  @music_gap 3
  # Decimal places kept in SVG numbers.
  @precision 3

  @doc """
  Download filename, e.g. `Waltz - G major - v2.svg` (or `.mid`), with
  the arrangement in it unless it is the solo grand piano:
  `Waltz - G major - Flute and Piano - v1.svg`.
  """
  @spec filename(Version.t()) :: String.t()
  @spec filename(Version.t(), String.t()) :: String.t()
  def filename(
        %Version{key: %Key{composition: composition} = key, number: number} = version,
        extension \\ "svg"
      ) do
    name = Enum.join([composition.name, Key.name(key)] ++ scored_for(version), " - ")
    "#{name} - v#{number}.#{extension}"
  end

  @doc "The SVG document for a version with its key and composition loaded."
  @spec svg(Version.t()) :: String.t()
  def svg(%Version{key: %Key{composition: %Composition{} = composition}} = version) do
    layout =
      Layout.layout(version.score, Context.from_version(version),
        width: page_width(),
        marking: version.tempo_text
      )

    lines = credit_lines(composition)
    scored_for = scored_for(version)
    scored_for_y = @margin + @title_size + subtitle_height(composition)

    top =
      scored_for_y + scored_for_height(scored_for) + length(lines) * credit_line_height() +
        @music_gap

    width = page_width() + 2 * @margin

    assigns = %{
      layout: layout,
      composition: composition,
      scored_for: scored_for,
      scored_for_y: scored_for_y + @scored_for_size + @subtitle_drop,
      lines: lines,
      width: width,
      height: top + layout.height + @margin,
      top: top,
      font_style: Phoenix.HTML.raw(@font_style)
    }

    document =
      ~H"""
      <svg
        xmlns="http://www.w3.org/2000/svg"
        viewBox={"0 0 #{n(@width)} #{n(@height)}"}
        width={"#{n(@width * mm_per_space())}mm"}
        height={"#{n(@height * mm_per_space())}mm"}
      >
        <defs>{@font_style}</defs>
        <rect width="100%" height="100%" fill="#fff" />
        <g fill="#000" font-family="serif" text-anchor="middle">
          <text
            x={n(@width / 2)}
            y={n(margin() + title_size())}
            font-size={title_size()}
            font-weight="bold"
          >
            {@composition.name}
          </text>
          <text
            :if={@composition.subtitle}
            x={n(@width / 2)}
            y={n(margin() + title_size() + subtitle_size() + subtitle_drop())}
            font-size={subtitle_size()}
          >
            {@composition.subtitle}
          </text>
          <text
            :for={name <- @scored_for}
            class="scored-for"
            x={n(@width / 2)}
            y={n(@scored_for_y)}
            font-size={scored_for_size()}
          >
            for {name}
          </text>
          <text
            :for={{line, i} <- Enum.with_index(@lines)}
            x={n(@width - margin())}
            y={n(@top - credit_raise() - (length(@lines) - 1 - i) * credit_line_height())}
            font-size={credit_size()}
            text-anchor="end"
          >
            {line}
          </text>
        </g>
        <g transform={"translate(#{margin()} #{n(@top)})"} color="#000">
          <.systems layout={@layout} />
        </g>
      </svg>
      """

    [~s(<?xml version="1.0" encoding="UTF-8"?>\n) | Safe.to_iodata(document)]
    |> IO.iodata_to_binary()
    |> strip_root_markers()
  end

  defp credit_line_height, do: @credit_size + @credit_leading

  defp credit_lines(composition) do
    [
      composition.composer && "Music: #{composition.composer}",
      composition.lyricist && "Words: #{composition.lyricist}",
      composition.arranger && "Arranged by #{composition.arranger}",
      composition.copyright && "© #{composition.copyright}"
    ]
    |> Enum.reject(&(&1 in [nil, ""]))
  end

  defp credit_raise, do: @credit_raise

  defp credit_size, do: @credit_size

  defp margin, do: @margin

  defp mm_per_space, do: @mm_per_space

  defp n(x) when is_integer(x), do: x
  defp n(x), do: Float.round(x, @precision)

  # LiveView marks template root tags with a valueless `phx-r` attribute.
  # That is fine in HTML but not in XML, which a standalone SVG must be.
  # What a version is scored for, unless it is the solo grand piano (an
  # arrangement without a slug): `["Flute and Piano"]` or `[]`.
  defp scored_for(%Version{arrangement: %Arrangement{slug: slug} = arrangement})
       when is_binary(slug) do
    [Arrangement.name(arrangement)]
  end

  defp scored_for(%Version{}), do: []

  defp scored_for_height([]), do: 0
  defp scored_for_height([_name]), do: @scored_for_size + @scored_for_gap

  defp scored_for_size, do: @scored_for_size

  defp strip_root_markers(svg), do: String.replace(svg, ~r/ phx-r(?=[\s>\/])/, "")

  defp subtitle_drop, do: @subtitle_drop

  defp subtitle_height(%Composition{subtitle: nil}), do: 0
  defp subtitle_height(_composition), do: @subtitle_size + @subtitle_gap

  defp subtitle_size, do: @subtitle_size

  defp title_size, do: @title_size
end
