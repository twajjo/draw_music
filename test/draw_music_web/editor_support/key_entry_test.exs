defmodule DrawMusicWeb.EditorSupport.KeyEntryTest do
  use ExUnit.Case, async: true

  alias DrawMusic.Music.{Context, Part, Score, Session}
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

  describe "edit/6" do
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
        Session.apply_edit(KeyEntry.edit([62], @quarter, :note, 0, false, nil), Score.new(1), ctx)

      {:ok, score, _ids} =
        Session.apply_edit(KeyEntry.edit([60], @quarter, :note, 0, true, nil), score, ctx)

      assert MusicHelpers.notes(score) == [{0, 0, "C4", :quarter, 0}, {0, 960, "D4", :quarter, 0}]
    end

    test "Overlay replaces what the keys cover" do
      ctx = %Context{}

      {:ok, score, _ids} =
        Session.apply_edit(KeyEntry.edit([62], @quarter, :note, 0, false, nil), Score.new(1), ctx)

      {:ok, score, _ids} =
        Session.apply_edit(KeyEntry.edit([60], @quarter, :note, 0, false, nil), score, ctx)

      assert MusicHelpers.notes(score) == [{0, 0, "C4", :quarter, 0}]
    end
  end

  describe "into a part" do
    setup do
      %{flute: Part.new(73), viola: Part.new(41), piano: Part.grand(0)}
    end

    test "entry_part picks the chosen part, else the first grand part, else the first", ctx do
      parts = [ctx.flute, ctx.viola, ctx.piano]

      assert KeyEntry.entry_part(parts, ctx.viola.id) == ctx.viola
      assert KeyEntry.entry_part(parts, nil) == ctx.piano
      assert KeyEntry.entry_part(parts, "gone") == ctx.piano
      assert KeyEntry.entry_part([ctx.flute, ctx.viola], nil) == ctx.flute
    end

    test "keys go onto a one-staff part's own staff", ctx do
      {:ok, score, _ids} = enter_part(ctx, ctx.flute, [72, 76])
      id = ctx.flute.id
      assert [{^id, :treble, _c5}, {^id, :treble, _e5}] = Enum.sort(placed(score))
    end

    test "a viola takes low keys on its alto staff", ctx do
      {:ok, score, _ids} = enter_part(ctx, ctx.viola, [55])
      id = ctx.viola.id
      assert [{^id, :alto, _g3}] = placed(score)
    end

    test "a grand part splits at middle C", ctx do
      {:ok, score, _ids} = enter_part(ctx, ctx.piano, [48, 64])
      id = ctx.piano.id
      assert [{^id, :bass, _c3}, {^id, :treble, _e4}] = Enum.sort(placed(score))
    end

    test "a key outside the part's range refuses the whole chord", ctx do
      assert {:error, _reason} = enter_part(ctx, ctx.flute, [72, 40])
    end

    test "a rest goes on the part's top staff", ctx do
      {:ok, score, [id]} = enter_part(ctx, ctx.viola, [40], :rest)
      viola = ctx.viola.id

      assert [%{staff: :alto, part_id: ^viola}] =
               for(m <- score.measures, r <- m.rests, r.id == id, do: r)
    end
  end

  defp enter(midis, length, row_kind, at_tick, ctx \\ %Context{}) do
    edit = KeyEntry.edit(midis, length, row_kind, at_tick, false, nil)
    Session.apply_edit(edit, Score.new(1), ctx)
  end

  # Keys played into `part` of a flute, viola and piano score.
  defp enter_part(ctx, part, midis, row_kind \\ :note) do
    score = %{Score.new(1) | parts: [ctx.flute, ctx.viola, ctx.piano]}

    Session.apply_edit(
      KeyEntry.edit(midis, @quarter, row_kind, 0, false, part),
      score,
      %Context{}
    )
  end

  defp placed(score) do
    for m <- score.measures, n <- m.notes, do: {n.part_id, n.staff, n.step}
  end

  defp staves(score), do: for(m <- score.measures, n <- m.notes, uniq: true, do: n.staff)
end
