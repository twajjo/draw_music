defmodule DrawMusic.Music.RecordingTest do
  use ExUnit.Case, async: true

  alias DrawMusic.Music.{Context, Part, Pitch, PlayedNote, Recording, Score, Timeline}

  # 120 quarters a minute: a quarter (960 ticks) is 500 ms, a sixteenth
  # (the grid) 125 ms.
  @quarter 960
  @bar 4 * @quarter
  @grid div(@quarter, 4)

  setup do
    flute = Part.new(73)
    piano = Part.grand(0)
    %{flute: flute, piano: piano, score: %{Score.new(2) | parts: [flute, piano]}, ctx: ctx()}
  end

  test "a phrase lands on the grid, in the part", ctx do
    take = [played(72, 0, 450), played(74, 500, 950), played(76, 1010, 1440)]

    assert {:ok, score, [_, _, _]} = record(ctx, ctx.flute, take)

    assert notes(score, ctx.ctx, ctx.flute) == [
             {0, @quarter, 72},
             {@quarter, @quarter, 74},
             {2 * @quarter, @quarter, 76}
           ]
  end

  test "a first note a little early snaps to the start; one too early is dropped", ctx do
    assert {:ok, score, _ids} = record(ctx, ctx.flute, [played(72, -50, 450)])
    assert [{0, _ticks, 72}] = notes(score, ctx.ctx, ctx.flute)

    assert {:ok, score, _ids} =
             record(ctx, ctx.flute, [played(71, -100, 400), played(72, 500, 950)])

    assert [{@quarter, _ticks, 72}] = notes(score, ctx.ctx, ctx.flute)
  end

  test "a piano take splits at middle C", ctx do
    assert {:ok, score, _ids} = record(ctx, ctx.piano, [played(60, 0, 450), played(48, 0, 450)])

    staves =
      for entry <- Timeline.flatten(score, ctx.ctx),
          entry.kind == :note,
          do: {Pitch.midi(entry.event.step, entry.event.alter), entry.event.staff}

    assert Enum.sort(staves) == [{48, :bass}, {60, :treble}]
  end

  test "the part's notes in the recorded bars are replaced; another part and later bars are kept",
       ctx do
    {:ok, score, _ids} = record(ctx, ctx.flute, [played(79, 0, 450)], 2 * @bar)
    {:ok, score, _ids} = record(%{ctx | score: score}, ctx.piano, [played(48, 0, 450)])
    {:ok, score, _ids} = record(%{ctx | score: score}, ctx.flute, [played(81, 0, 450)])
    {:ok, score, _ids} = record(%{ctx | score: score}, ctx.flute, [played(72, 500, 950)])

    assert notes(score, ctx.ctx, ctx.flute) == [
             {@quarter, @quarter, 72},
             {2 * @bar, @quarter, 79}
           ]

    assert notes(score, ctx.ctx, ctx.piano) == [{0, @quarter, 48}]
  end

  test "a take past the end adds bars, and a note across a barline is tied", ctx do
    # From the start of bar 2 (the last), a note from beat 4 for two beats.
    assert {:ok, score, _ids} = record(ctx, ctx.flute, [played(72, 1500, 2450)], @bar)

    assert length(score.measures) == 3
    assert [{start, @quarter, 72}, {next, @quarter, 72}] = notes(score, ctx.ctx, ctx.flute)
    assert {start, next} == {@bar + 3 * @quarter, 2 * @bar}

    [first | _rest] = for m <- score.measures, n <- m.notes, n.part_id == ctx.flute.id, do: n
    assert first.tie_to
  end

  test "keys out of the part's range are left out, and counted", ctx do
    take = [played(40, 0, 450), played(72, 0, 450), played(100, 500, 950)]

    assert Recording.outside(take, ctx.flute) == 2
    assert {:ok, score, _ids} = record(ctx, ctx.flute, take)
    assert [{0, @quarter, 72}] = notes(score, ctx.ctx, ctx.flute)
  end

  test "nothing played, or nothing in range, changes nothing", ctx do
    assert record(ctx, ctx.flute, []) == {:error, :nothing_played}
    assert record(ctx, ctx.flute, [played(40, 0, 450)]) == {:error, :nothing_played}
  end

  test "a take from a pickup bar starts at its first tick", ctx do
    ctx = %{ctx | ctx: %{ctx.ctx | pickup_ticks: @quarter}}

    assert {:ok, score, _ids} = record(ctx, ctx.flute, [played(72, 0, 450), played(74, 500, 950)])
    assert [{0, @quarter, 72}, {@quarter, @quarter, 74}] = notes(score, ctx.ctx, ctx.flute)
  end

  test "the grid follows the barlines when the pickup isn't a whole grid step", ctx do
    # An eighth pickup, a quarter grid: bar 1 starts at tick 480.
    pickup = div(@quarter, 2)
    ctx = %{ctx | ctx: %{ctx.ctx | pickup_ticks: pickup}}
    take = [played(72, 0, 450), played(74, 500, 950)]

    assert {:ok, score, _ids} = record(ctx, ctx.flute, take, pickup, @quarter)

    assert [{^pickup, @quarter, 72}, {start, @quarter, 74}] = notes(score, ctx.ctx, ctx.flute)
    assert start == pickup + @quarter
  end

  test "a note a little early snaps to the start of a later bar, too", ctx do
    # A dotted-quarter pickup, a quarter grid, a key 20 ms early for bar 1.
    pickup = div(3 * @quarter, 2)
    ctx = %{ctx | ctx: %{ctx.ctx | pickup_ticks: pickup}}

    assert {:ok, score, _ids} = record(ctx, ctx.flute, [played(72, -20, 450)], pickup, @quarter)
    assert [{^pickup, @quarter, 72}] = notes(score, ctx.ctx, ctx.flute)
  end

  test "a pickup note played on its first tick is kept, off the barline grid", ctx do
    # An eighth pickup, a quarter grid, from the pickup's start.
    ctx = %{ctx | ctx: %{ctx.ctx | pickup_ticks: div(@quarter, 2)}}

    assert {:ok, score, _ids} = record(ctx, ctx.flute, [played(72, 0, 200)], 0, @quarter)
    assert [{0, _ticks, 72}] = notes(score, ctx.ctx, ctx.flute)
  end

  test "the grid is chosen by name" do
    assert Recording.grid_ticks(:quarter) == @quarter
    assert Recording.grid_ticks(:eighth) == div(@quarter, 2)
    assert Recording.grid_ticks(:sixteenth) == @grid
  end

  defp ctx, do: %Context{tempo_bpm: 120}

  # `{start, ticks, midi}` of the part's notes, tied pieces apart.
  defp notes(%Score{} = score, ctx, part) do
    notes =
      for entry <- Timeline.flatten(score, ctx),
          entry.kind == :note,
          entry.event.part_id == part.id,
          do: {entry.start, entry.ticks, Pitch.midi(entry.event.step, entry.event.alter)}

    Enum.sort(notes)
  end

  defp played(midi, on_ms, off_ms), do: %PlayedNote{midi: midi, on_ms: on_ms, off_ms: off_ms}

  defp record(ctx, part, notes, from_tick \\ 0, grid_ticks \\ @grid) do
    recording = %Recording{from_tick: from_tick, notes: notes, part: part, grid_ticks: grid_ticks}
    Recording.record(ctx.score, ctx.ctx, recording)
  end
end
