defmodule DrawMusic.Engraving.ClefsTest do
  @moduledoc """
  Every staff layout has its clef and its positions: treble 8vb (a treble
  staff an octave down), alto and tenor (middle C on the middle or fourth
  line), each with its key signature where engravers write it.
  """
  use ExUnit.Case, async: true

  import DrawMusic.MusicHelpers, only: [pitch!: 1]

  alias DrawMusic.Engraving.{Layout, Staff, StaffPlace}
  alias DrawMusic.Music.{Context, Part, Score, Stems}

  @middle_c elem(pitch!("C4"), 0)

  test "middle C sits on the alto staff's middle line and the tenor staff's fourth" do
    assert Staff.y(place(:alto), @middle_c) == 2
    assert Staff.y(place(:tenor), @middle_c) == 1
  end

  test "the treble 8vb staff reads a treble staff an octave down" do
    {g3, _alter} = pitch!("G3")
    {g4, _alter} = pitch!("G4")

    assert Staff.y(place(:treble_8vb), g3) == Staff.y(place(:treble), g4)
  end

  test "key signatures sit where engravers write them" do
    {f4, _} = pitch!("F4")
    {f3, _} = pitch!("F3")
    {b3, _} = pitch!("B3")

    assert Staff.key_signature_steps(place(:alto), 1) == [f4]
    assert Staff.key_signature_steps(place(:tenor), 1) == [f3]
    assert Staff.key_signature_steps(place(:tenor), -1) == [b3]
    assert Staff.key_signature_steps(place(:treble_8vb), 1) == [f4]
  end

  test "each layout opens with its clef, on its clef line" do
    parts =
      for layout <- [:treble_8vb, :alto, :tenor],
          do: %{Part.grand(0) | id: Ecto.UUID.generate(), layout: layout}

    score = %{Score.new() | parts: parts}
    [system | _] = Layout.layout(score, %Context{}).systems

    clefs = for %{role: :clef, glyph: glyph, y: y} <- system.items, do: {glyph, y}
    [{:gClef8vb, y_8vb}, {:cClef, y_alto}, {:cClef, y_tenor}] = clefs

    # Staves stack 0, 14 and 28 apart (parts 10 spaces apart).
    assert y_8vb == 3
    assert y_alto == 14 + 2
    assert y_tenor == 28 + 1
  end

  test "stems turn at each staff's middle line" do
    {d4, _} = pitch!("D4")
    {b3, _} = pitch!("B3")

    assert Stems.direction(:alto, [d4]) == :down
    assert Stems.direction(:alto, [b3]) == :up
    assert Stems.direction(:tenor, [b3]) == :down
  end

  defp place(kind), do: %StaffPlace{staff: {nil, kind}, top: 0}
end
