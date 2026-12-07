defmodule DrawMusicWeb.Score.ExportTest do
  @moduledoc """
  The SVG export of a version with parts: what it is scored for under the
  title, each part's name at the left of its staves, and the arrangement in
  the file name. The solo grand piano exports as it always has.
  """
  use ExUnit.Case, async: true

  alias DrawMusic.Library.{Arrangement, Composition, Key, Version}
  alias DrawMusic.Music.{Measure, Part, Score}
  alias DrawMusicWeb.Score.Export

  setup do
    flute = %{Part.grand(73) | name: "Flute", short_name: "Fl.", layout: :treble}
    piano = %{Part.grand(0) | name: "Piano", short_name: "Pno."}
    %{duo: version([flute, piano], "flute-piano"), solo: version([Part.grand(0)], nil)}
  end

  test "a solo piano version exports as before", %{solo: solo} do
    svg = parse(Export.svg(solo))

    assert texts(svg, ".scored-for") == []
    assert texts(svg, ".part-name") == []
    assert Export.filename(solo) == "Waltz - G major - v2.svg"
  end

  test "an arrangement says what it is scored for, and names its parts", %{duo: duo} do
    svg = parse(Export.svg(duo))

    assert texts(svg, ".scored-for") == ["for Flute and Piano"]
    assert texts(svg, ".part-name") == ["Flute", "Piano"]
  end

  test "an arrangement's file name says which it is", %{duo: duo} do
    assert Export.filename(duo) == "Waltz - G major - Flute and Piano - v2.svg"
    assert Export.filename(duo, "mid") == "Waltz - G major - Flute and Piano - v2.mid"
  end

  defp parse(svg), do: LazyHTML.from_document(svg)

  defp texts(svg, selector) do
    svg
    |> LazyHTML.query(selector)
    |> Enum.map(&(&1 |> LazyHTML.text() |> String.trim()))
  end

  defp version(parts, slug) do
    composition = %Composition{name: "Waltz"}
    score = %{Score.new() | parts: parts, measures: [Measure.new()]}

    %Version{
      number: 2,
      key: %Key{sf: 1, mode: :major, composition: composition},
      arrangement: %Arrangement{parts: parts, slug: slug},
      score: score
    }
  end
end
