defmodule DrawMusic.Engraving.StaffStackTest do
  @moduledoc """
  A score's staves are stacked down each system: a part's own staves 8
  staff spaces apart, parts 10 apart, and everything drawn on a staff sits
  where its staff is.
  """
  use ExUnit.Case, async: true

  import DrawMusic.MusicHelpers, only: [pitch!: 1]

  alias DrawMusic.Engraving.{Layout, Line, Staff, StaffPlace, StaffStack}
  alias DrawMusic.Music.{Context, Measure, Note, Part, Score, Staves}

  @ctx %Context{}

  setup do
    flute = %{Part.grand(73) | layout: :treble}
    piano = Part.grand(0)
    %{flute: flute.id, piano: piano.id, parts: [flute, piano]}
  end

  test "a one-part grand score stacks as the grand staff always has" do
    stack = StaffStack.new(Staves.of(Score.new()))

    assert Enum.map(stack, & &1.top) == [Staff.top(:treble), Staff.top(:bass)]
    assert StaffStack.bottom(stack) == Staff.bottom()
  end

  test "a part's staves are 8 spaces apart and parts 10", ctx do
    stack = StaffStack.new(Staves.of(%{Score.new() | parts: ctx.parts}))

    assert [
             %StaffPlace{staff: {flute, :treble}, top: 0},
             %StaffPlace{staff: {piano, :treble}, top: 14},
             %StaffPlace{staff: {piano, :bass}, top: 26}
           ] = stack

    assert {flute, piano} == {ctx.flute, ctx.piano}
    assert StaffStack.part_spans(stack) == [{0, 4}, {14, 30}]
  end

  test "each staff gets its lines and clef, and bar lines break between parts", ctx do
    items = items(score([], ctx))

    staff_line_ys = for %Line{role: :staff, y1: y} <- items, uniq: true, do: y
    assert length(staff_line_ys) == 15

    clefs = for %{role: :clef, glyph: glyph} <- items, do: glyph
    assert clefs == [:gClef, :gClef, :fClef]

    bar_spans = for %Line{role: :barline, y1: y1, y2: y2} <- items, uniq: true, do: {y1, y2}
    assert {0, 4} in bar_spans and {14, 30} in bar_spans
  end

  test "a note is drawn on its own part's staff", ctx do
    flute_note = note(ctx.flute)
    piano_note = note(ctx.piano)

    heads =
      for %{role: :notehead, id: id, y: y} <- items(score([flute_note, piano_note], ctx)),
          into: %{},
          do: {id, y}

    assert heads[piano_note.id] - heads[flute_note.id] == 14
  end

  defp items(score) do
    for system <- Layout.layout(score, @ctx).systems, item <- system.items, do: item
  end

  defp note(part_id) do
    {step, alter} = pitch!("C5")

    %Note{
      id: Ecto.UUID.generate(),
      part_id: part_id,
      staff: :treble,
      offset: 0,
      value: :whole,
      step: step,
      alter: alter
    }
  end

  defp score(notes, ctx) do
    %{Score.new() | parts: ctx.parts, measures: [%{Measure.new() | notes: notes}]}
  end
end
