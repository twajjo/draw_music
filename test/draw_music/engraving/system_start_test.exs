defmodule DrawMusic.Engraving.SystemStartTest do
  @moduledoc """
  The left edge of a system: a solo grand staff keeps its brace alone;
  several parts get their names (full, then short), a brace for each grand
  part and a bracket joining them all.
  """
  use ExUnit.Case, async: true

  alias DrawMusic.Engraving.{Brace, Glyph, Line, PartName, StaffStack, SystemStart}
  alias DrawMusic.Music.{Part, Score, Staves}

  setup do
    flute = %{Part.grand(73) | name: "Flute", short_name: "Fl.", layout: :treble}
    piano = %{Part.grand(0) | name: "Piano", short_name: "Pno."}
    %{flute: flute, piano: piano}
  end

  test "a solo grand staff has its brace and opening bar line, and no name" do
    score = %{Score.new() | parts: [Part.grand(0)]}
    start = start(score, true)

    assert [%Brace{x: 0, y1: 0, y2: 16}, %Line{role: :barline, x1: x}] = start.items
    assert x == start.line_x
  end

  test "a solo single staff has neither brace nor bar line" do
    score = %{Score.new() | parts: [%{Part.grand(73) | layout: :treble}]}

    assert %SystemStart{items: [], line_x: 0} = start(score, true)
  end

  test "parts are named, braced and bracketed", ctx do
    score = %{Score.new() | parts: [ctx.flute, ctx.piano]}
    start = start(score, true)

    assert [{"Flute", flute_y}, {"Piano", piano_y}] =
             for(%PartName{text: text, y: y} <- start.items, do: {text, y})

    # Centred on the flute's staff, and on the piano's two.
    assert flute_y == 2
    assert piano_y == (14 + 30) / 2

    assert [%Brace{y1: 14, y2: 30}] = for(%Brace{} = brace <- start.items, do: brace)
    assert [%Line{role: :bracket, y1: 0, y2: 30}] = lines(start, :bracket)
    assert [:bracketTop, :bracketBottom] = for(%Glyph{glyph: glyph} <- start.items, do: glyph)
    assert [%Line{x1: x, y1: 0, y2: 30}] = lines(start, :barline)
    assert x == start.line_x
  end

  test "later systems use short names, and need less room", ctx do
    score = %{Score.new() | parts: [ctx.flute, ctx.piano]}
    first = start(score, true)
    later = start(score, false)

    assert ["Fl.", "Pno."] = for(%PartName{text: text} <- later.items, do: text)
    assert later.line_x < first.line_x
  end

  test "a part without a short name keeps its name", ctx do
    score = %{Score.new() | parts: [%{ctx.flute | short_name: nil}, ctx.piano]}

    assert ["Flute", "Pno."] = for(%PartName{text: text} <- start(score, false).items, do: text)
  end

  test "parts without a grand staff have no brace", ctx do
    viola = %{Part.grand(41) | name: "Viola", layout: :alto}
    start = start(%{Score.new() | parts: [ctx.flute, viola]}, true)

    assert [] = for(%Brace{} = brace <- start.items, do: brace)
    assert [%Line{role: :bracket}] = lines(start, :bracket)
  end

  defp lines(start, role), do: for(%Line{role: ^role} = line <- start.items, do: line)

  defp start(score, first?) do
    score
    |> Staves.of()
    |> StaffStack.new()
    |> SystemStart.new(score.parts, first?)
  end
end
