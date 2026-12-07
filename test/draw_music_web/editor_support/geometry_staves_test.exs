defmodule DrawMusicWeb.EditorSupport.GeometryStavesTest do
  @moduledoc """
  Engraving names each staff with its part; until the browser knows where
  each part's staves are (`plans/parts-arrangements.md`, PR 9b), the
  geometry it is sent names them by kind, as it always has.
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

  test "the browser is sent the staves by kind", ctx do
    payload = Geometry.encode(ctx.engraved, @ctx)
    [measure] = hd(payload.systems).measures

    assert [[:treble], [:bass]] =
             for(column <- measure.columns, column.staves != [], do: column.staves)

    assert measure.bar_rests == [:treble]
    assert %{"systems" => [_system]} = payload |> Jason.encode!() |> Jason.decode!()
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
