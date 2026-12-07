defmodule DrawMusicWeb.EditorSupport.GeometryStavesTest do
  @moduledoc """
  Engraving names each staff with its part, and the geometry the browser
  is sent names it by key (`DrawMusic.Music.Staves.key/1`).
  """
  use ExUnit.Case, async: true

  import DrawMusic.MusicHelpers, only: [pitch!: 1]

  alias DrawMusic.Engraving.Layout
  alias DrawMusic.Music.{Context, Measure, Note, Part, Score}
  alias DrawMusicWeb.EditorSupport.Geometry

  @ctx %Context{}

  setup do
    flute = %{Part.grand(73) | layout: :treble}
    piano = Part.grand(0)
    notes = [note(flute.id, :treble, 0), note(piano.id, :bass, 960)]
    score = %{Score.new() | parts: [flute, piano], measures: [%{Measure.new() | notes: notes}]}
    %{flute: flute.id, piano: piano.id, engraved: Layout.layout(score, @ctx)}
  end

  test "engraving names each column's and bar rest's staves with their part", ctx do
    [measure] = hd(ctx.engraved.systems).measures

    assert [[{flute, :treble}], [{piano, :bass}]] =
             for(column <- measure.columns, column.staves != [], do: column.staves)

    assert {flute, piano} == {ctx.flute, ctx.piano}
    assert measure.bar_rests == [{ctx.piano, :treble}]
  end

  test "the browser is sent the staves by key", ctx do
    payload = Geometry.encode(ctx.engraved, @ctx)
    [measure] = hd(payload.systems).measures
    flute_treble = "#{ctx.flute}:treble"
    piano_treble = "#{ctx.piano}:treble"
    piano_bass = "#{ctx.piano}:bass"

    assert [[^flute_treble], [^piano_bass]] =
             for(column <- measure.columns, column.staves != [], do: column.staves)

    assert measure.bar_rests == [piano_treble]
    assert %{"systems" => [_system]} = payload |> Jason.encode!() |> Jason.decode!()
  end

  test "the browser is sent every staff, top to bottom, with its part", ctx do
    staves = Geometry.encode(ctx.engraved, @ctx).staves

    assert Enum.map(staves, &{&1.key, &1.part}) == [
             {"#{ctx.flute}:treble", ctx.flute},
             {"#{ctx.piano}:treble", ctx.piano},
             {"#{ctx.piano}:bass", ctx.piano}
           ]

    assert staves
           |> Enum.map(& &1.top)
           |> Enum.chunk_every(2, 1, :discard)
           |> Enum.all?(fn [a, b] -> a < b end)
  end

  defp note(part_id, staff, offset) do
    {step, alter} = pitch!(if staff == :treble, do: "C5", else: "C3")

    %Note{
      id: Ecto.UUID.generate(),
      part_id: part_id,
      staff: staff,
      offset: offset,
      value: :quarter,
      step: step,
      alter: alter
    }
  end
end
