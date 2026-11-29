defmodule DrawMusicWeb.EditorSupport.KeyEntryTest do
  use ExUnit.Case, async: true

  alias DrawMusic.Music.{Context, Score, Session}
  alias DrawMusic.MusicHelpers
  alias DrawMusicWeb.EditorSupport.{Armed, KeyEntry}

  @quarter {:picked, {:quarter, 0}}

  describe "held/2" do
    test "rounds how long the keys were held to the nearest value, at the tempo" do
      # At 60 BPM a quarter lasts a second.
      assert KeyEntry.held(1000, 60) == {:quarter, 0}
      assert KeyEntry.held(1450, 60) == {:quarter, 1}
      assert KeyEntry.held(480, 60) == {:eighth, 0}
      assert KeyEntry.held(500, 120) == {:quarter, 0}
    end

    test "stays between a whole note and a 16th" do
      assert KeyEntry.held(20_000, 60) == {:whole, 0}
      assert KeyEntry.held(5, 60) == {:sixteenth, 0}
    end
  end

  describe "picked/1" do
    test "is the palette's value and dots, or a quarter" do
      assert KeyEntry.picked(%Armed{kind: :note, value: :eighth, dots: 1}) == {:eighth, 1}
      assert KeyEntry.picked(%Armed{kind: :rest, value: :half}) == {:half, 0}
      assert KeyEntry.picked(%Armed{kind: :tie, value: :quarter}) == {:quarter, 0}
      assert KeyEntry.picked(nil) == {:quarter, 0}
    end
  end

  describe "edit/5" do
    test "keys from middle C up are a chord on the treble staff" do
      {:ok, score, ids} = enter([67, 60, 64], @quarter, :note, 0)

      assert MusicHelpers.notes(score) == [
               {0, 0, "C4", :quarter, 0},
               {0, 0, "E4", :quarter, 0},
               {0, 0, "G4", :quarter, 0}
             ]

      assert staves(score) == [:treble]
      assert length(ids) == 3
    end

    test "keys below middle C go on the bass staff, at the same time" do
      {:ok, score, _ids} = enter([48, 72], {:picked, {:half, 0}}, :note, 960)

      assert Enum.sort(MusicHelpers.notes(score)) == [
               {0, 960, "C3", :half, 0},
               {0, 960, "C5", :half, 0}
             ]

      assert Enum.sort(staves(score)) == [:bass, :treble]
    end

    test "each key is spelled in the key" do
      {:ok, score, _ids} = enter([70], @quarter, :note, 0, %Context{sf: -1})
      assert MusicHelpers.notes(score) == [{0, 0, "B♭4", :quarter, 0}]
    end

    test "a held length is rounded at the tempo where the keys go" do
      # The default tempo is 100 BPM: a quarter lasts 600 ms.
      {:ok, score, _ids} = enter([60], {:held, 1200}, :note, 0)
      assert MusicHelpers.notes(score) == [{0, 0, "C4", :half, 0}]
    end

    test "on the rest row, a rest goes on the treble staff whatever was played" do
      {:ok, score, [id]} = enter([40, 50], @quarter, :rest, 0)

      assert MusicHelpers.notes(score) == []

      assert [%{staff: :treble, value: :quarter}] =
               for(m <- score.measures, r <- m.rests, r.id == id, do: r)
    end

    test "at the end of the piece, a bar is added for the keys" do
      {:ok, score, _ids} = enter([60], @quarter, :note, 3840)
      assert MusicHelpers.notes(score) == [{1, 0, "C4", :quarter, 0}]
    end

    test "Insert puts the keys in front of what's there and moves it right" do
      ctx = %Context{}

      {:ok, score, _ids} =
        Session.apply_edit(KeyEntry.edit([62], @quarter, :note, 0, false), Score.new(1), ctx)

      {:ok, score, _ids} =
        Session.apply_edit(KeyEntry.edit([60], @quarter, :note, 0, true), score, ctx)

      assert MusicHelpers.notes(score) == [{0, 0, "C4", :quarter, 0}, {0, 960, "D4", :quarter, 0}]
    end

    test "Overlay replaces what the keys cover" do
      ctx = %Context{}

      {:ok, score, _ids} =
        Session.apply_edit(KeyEntry.edit([62], @quarter, :note, 0, false), Score.new(1), ctx)

      {:ok, score, _ids} =
        Session.apply_edit(KeyEntry.edit([60], @quarter, :note, 0, false), score, ctx)

      assert MusicHelpers.notes(score) == [{0, 0, "C4", :quarter, 0}]
    end
  end

  defp enter(midis, length, row_kind, at_tick, ctx \\ %Context{}) do
    Session.apply_edit(KeyEntry.edit(midis, length, row_kind, at_tick, false), Score.new(1), ctx)
  end

  defp staves(score), do: for(m <- score.measures, n <- m.notes, uniq: true, do: n.staff)
end
