defmodule DrawMusic.Music.StavesTest do
  @moduledoc """
  Every note and rest is on a staff of a part: those saved before parts go
  in the first part, and what the editor places or fills in gets a part.
  """
  use ExUnit.Case, async: true

  import DrawMusic.MusicHelpers, only: [placement: 2]

  alias DrawMusic.Music.{Context, Editing, Measure, Note, Part, Rest, Score, Staves}

  test "a score's staves are its parts', top to bottom" do
    flute = %{Part.grand(73) | layout: :treble}
    piano = Part.grand(0)
    score = %{Score.new() | parts: [flute, piano]}

    assert Staves.of(score) == [{flute.id, :treble}, {piano.id, :treble}, {piano.id, :bass}]
  end

  test "notes and rests saved before parts go in the first part" do
    note = %Note{staff: :bass, offset: 0, value: :quarter, step: 28}
    rest = %Rest{staff: :treble, offset: 0, value: :whole}
    score = %{Score.new() | measures: [%{Measure.new() | notes: [note], rests: [rest]}]}

    %Score{parts: [%Part{id: part_id}], measures: [measure]} = Score.with_parts(score, 0)

    assert [%Note{part_id: ^part_id}] = measure.notes
    assert [%Rest{part_id: ^part_id}] = measure.rests
    assert Staves.of_event(hd(measure.notes)) == {part_id, :bass}
  end

  test "a placed note, and the rests filling the bar around it, are in the first part" do
    score = Score.with_parts(Score.new(), 0)
    [%Part{id: part_id}] = score.parts
    placement = placement("C4", %{staff: :treble, offset: 0, value: :quarter})

    {:ok, placed, _id} = Editing.place_note(score, %Context{}, 0, placement)

    [measure] = placed.measures
    assert Enum.all?(measure.notes ++ measure.rests, &(&1.part_id == part_id))
  end
end
