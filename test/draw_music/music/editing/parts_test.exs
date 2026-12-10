defmodule DrawMusic.Music.Editing.PartsTest do
  @moduledoc """
  Applying a new list of parts to a score (the parts dialog's Apply): parts
  removed, added, reordered, renamed and re-instrumented, by part id.
  """
  use ExUnit.Case, async: true

  import DrawMusic.MusicHelpers

  alias DrawMusic.Music.{Context, Duration, Editing, Part, Score, Staves}

  @ctx %Context{}

  setup do
    flute = Part.new(73)
    piano = Part.grand(0)
    %{flute: flute, piano: piano, score: %{Score.new(2) | parts: [flute, piano]}}
  end

  test "a removed part takes its notes and rests with it", ctx do
    score = place(ctx.score, ctx.flute, :treble, "G4")
    score = place(score, ctx.piano, :bass, "C3")

    assert {:ok, applied} = Editing.apply_parts(score, @ctx, [ctx.piano])
    assert applied.parts == [ctx.piano]
    assert [{0, 0, "C3", :quarter, 0}] = notes(applied)
    assert Enum.all?(events(applied), &(&1.part_id == ctx.piano.id))
  end

  test "an added part starts empty, with bar rests", ctx do
    viola = Part.new(41)

    assert {:ok, applied} = Editing.apply_parts(ctx.score, @ctx, ctx.score.parts ++ [viola])

    viola_rests = for m <- applied.measures, r <- m.rests, r.part_id == viola.id, do: r
    assert length(viola_rests) == 2
    assert Enum.all?(viola_rests, &(&1.staff == :alto))
  end

  test "parts follow the new list's order", ctx do
    assert {:ok, applied} = Editing.apply_parts(ctx.score, @ctx, [ctx.piano, ctx.flute])
    assert Staves.of(applied) |> Enum.map(&elem(&1, 0)) |> hd() == ctx.piano.id
  end

  test "renaming a part touches no note", ctx do
    score = place(ctx.score, ctx.flute, :treble, "G4")
    renamed = %{ctx.flute | name: "Flauto", short_name: "Fl."}

    assert {:ok, applied} = Editing.apply_parts(score, @ctx, [renamed, ctx.piano])
    assert hd(applied.parts).name == "Flauto"
    assert applied.measures == score.measures
  end

  test "re-instrumenting a piano with a C3 as a flute is refused", ctx do
    score = place(ctx.score, ctx.piano, :treble, "C3")
    flute = %{ctx.piano | instrument: 73, layout: :treble}

    assert {:error, {:out_of_range, 1, {1, 1}}} =
             Editing.apply_parts(score, @ctx, [ctx.flute, flute])
  end

  test "a change elsewhere leaves notes already out of their part's range alone", ctx do
    piano_flute = %{ctx.flute | instrument: 0}
    score = place(%{ctx.score | parts: [piano_flute, ctx.piano]}, piano_flute, :treble, "C3")
    # Saved before parts had ranges: the part has since become a flute.
    score = %{score | parts: [ctx.flute, ctx.piano]}
    renamed = %{ctx.piano | name: "Klavier"}

    assert {:ok, applied} = Editing.apply_parts(score, @ctx, [ctx.flute, renamed])
    assert [{0, 0, "C3", :quarter, 0}] = notes(applied)
  end

  test "a flute made a viola can share a bar with a longer note of another part", ctx do
    score = place(ctx.score, ctx.flute, :treble, "G4", value: :half)
    viola = Part.new(41)
    score = place(%{score | parts: [ctx.flute, viola, ctx.piano]}, viola, :alto, "G4")
    flute_as_viola = %{ctx.flute | instrument: 41, layout: :alto}

    assert {:ok, _applied} = Editing.apply_parts(score, @ctx, [flute_as_viola, viola, ctx.piano])
  end

  test "a grand part put on one staff moves its bass notes up, into a free voice", ctx do
    score = place(ctx.score, ctx.piano, :treble, "C5")
    score = place(score, ctx.piano, :bass, "C3", value: :half)
    treble_only = %{ctx.piano | layout: :treble}

    assert {:ok, applied} = Editing.apply_parts(score, @ctx, [ctx.flute, treble_only])

    piano_notes = for m <- applied.measures, n <- m.notes, do: {n.staff, n.voice, n.step}
    assert Enum.sort(piano_notes) == [{:treble, 1, 35}, {:treble, 2, 21}]
  end

  test "tied bass notes stay tied when they move up", ctx do
    at = %{part_id: ctx.piano.id, staff: :bass, value: :quarter}
    {score, first} = note!(ctx.score, @ctx, 0, "C3", Map.put(at, :offset, 0))
    {score, second} = note!(score, @ctx, 0, "C3", Map.put(at, :offset, Duration.ticks(:quarter)))
    {:ok, score} = Editing.tie(score, @ctx, first, second)
    treble_only = %{ctx.piano | layout: :treble}

    assert {:ok, applied} = Editing.apply_parts(score, @ctx, [ctx.flute, treble_only])
    assert tie_chain(applied, first) == [first, second]
  end

  test "a grand part put on one staff is refused when no voice is free", ctx do
    # Each voice a different length, so none is a chord the bass note joins.
    values = [:whole, :half, :quarter, :eighth]

    score =
      Enum.reduce(Enum.zip(1..4, values), ctx.score, fn {voice, value}, score ->
        place(score, ctx.piano, :treble, "C5", index: 1, voice: voice, value: value)
      end)

    score = place(score, ctx.piano, :bass, "C3", index: 1, value: :sixteenth)
    treble_only = %{ctx.piano | layout: :treble}

    assert {:error, {:no_free_voice, {2, 2}}} =
             Editing.apply_parts(score, @ctx, [ctx.flute, treble_only])
  end

  test "a one-staff part given another clef keeps its notes, on the new staff", ctx do
    score = place(ctx.score, ctx.flute, :treble, "G4")
    alto = %{ctx.flute | instrument: 41, layout: :alto}

    assert {:ok, applied} = Editing.apply_parts(score, @ctx, [alto, ctx.piano])
    assert [{0, 0, "G4", :quarter, 0}] = notes(applied)

    for event <- events(applied), event.part_id == alto.id do
      assert event.staff == :alto
    end
  end

  test "a one-staff part made grand keeps its notes on the treble", ctx do
    score = place(ctx.score, ctx.flute, :treble, "G4")
    grand = %{ctx.flute | layout: :grand}

    assert {:ok, applied} = Editing.apply_parts(score, @ctx, [grand, ctx.piano])
    assert [%{staff: :treble}] = for(m <- applied.measures, n <- m.notes, do: n)
  end

  test "a score keeps at least one part", ctx do
    assert {:error, :no_parts} = Editing.apply_parts(ctx.score, @ctx, [])
  end

  test "a score has at most 16 parts", ctx do
    parts = for _ <- 1..17, do: Part.new(73)

    assert {:error, :too_many_parts} = Editing.apply_parts(ctx.score, @ctx, parts)
  end

  defp events(score), do: for(m <- score.measures, e <- m.notes ++ m.rests, do: e)

  # Places a note at the start of bar `index` (default the first): a
  # quarter in voice 1 unless `value` or `voice` say otherwise.
  defp place(score, part, staff, spn, opts \\ []) do
    opts = Keyword.merge([index: 0, voice: 1, value: :quarter], opts)
    at = %{part_id: part.id, staff: staff, offset: 0, value: opts[:value], voice: opts[:voice]}
    {score, _id} = note!(score, @ctx, opts[:index], spn, at)
    score
  end
end
