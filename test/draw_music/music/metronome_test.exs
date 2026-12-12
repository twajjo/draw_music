defmodule DrawMusic.Music.MetronomeTest do
  use ExUnit.Case, async: true

  alias DrawMusic.Music.{Click, Context, Measure, Metronome, Score, TempoChange}

  @quarter 960
  @bar 4 * @quarter

  test "one bar of count-in clicks four times before 0, then on every beat" do
    metronome = Metronome.schedule(score(2), ctx(), 0, 1)

    assert times(metronome) == Enum.map(-4..7, &(&1 * 500.0))
    assert accented(metronome) == [-2000.0, 0.0, 2000.0]
    assert metronome.beats_per_bar == 4
  end

  test "no count-in starts on the first beat" do
    assert [%Click{at_ms: +0.0, accent?: true} | _rest] =
             Metronome.schedule(score(1), ctx(), 0, 0).clicks
  end

  test "6/8 clicks on the dotted quarter" do
    metronome = Metronome.schedule(score(1), ctx(time_num: 6, time_den: 8), 0, 0)

    # A dotted quarter at 120 quarters a minute lasts 750 ms.
    assert times(metronome) == [0.0, 750.0]
    assert metronome.beats_per_bar == 2
  end

  test "clicks follow a tempo change" do
    score = %{score(2) | tempos: [%TempoChange{tick: @bar, bpm: 60}]}

    assert times(Metronome.schedule(score, ctx(), 0, 0)) ==
             [0.0, 500.0, 1000.0, 1500.0, 2000.0, 3000.0, 4000.0, 5000.0]
  end

  test "a take from bar 3 starts its clicks at bar 3, counting in at the tempo there" do
    score = %{score(3) | tempos: [%TempoChange{tick: 2 * @bar, bpm: 60}]}
    metronome = Metronome.schedule(score, ctx(), 2 * @bar, 1)

    assert times(metronome) == Enum.map(-4..3, &(&1 * 1000.0))
  end

  test "past the score's end it clicks one bar on, and gives the last beat's length" do
    metronome = Metronome.schedule(score(1), ctx(), @bar, 0)

    assert times(metronome) == [0.0, 500.0, 1000.0, 1500.0]
    assert metronome.beat_ms_after == 500.0
  end

  test "a pickup bar counts its beats back from the barline; the full bar's downbeat is accented" do
    metronome = Metronome.schedule(score(2), ctx(pickup_ticks: @quarter), 0, 0)

    assert times(metronome) == [0.0, 500.0, 1000.0, 1500.0, 2000.0]
    assert accented(metronome) == [500.0]
  end

  test "a count-in runs straight into a one-beat pickup, a bar before the barline" do
    metronome = Metronome.schedule(score(2), ctx(pickup_ticks: @quarter), 0, 1)

    assert times(metronome) == [-1500.0, -1000.0, -500.0, 0.0, 500.0, 1000.0, 1500.0, 2000.0]
    assert accented(metronome) == [-1500.0, 500.0]
  end

  test "a pickup shorter than a beat keeps the pulse from the count-in" do
    metronome = Metronome.schedule(score(2), ctx(pickup_ticks: div(@quarter, 2)), 0, 1)

    # The barline is an eighth (250 ms) after the take's start.
    assert times(metronome) == [-1750.0, -1250.0, -750.0, -250.0, 250.0, 750.0, 1250.0, 1750.0]
    assert accented(metronome) == [-1750.0, 250.0]
  end

  test "the count-in is at the tempo where a rit. starts" do
    score = %{score(2) | tempos: [%TempoChange{tick: 0, bpm: 120, to_tick: 2 * @bar, to_bpm: 60}]}

    assert score |> Metronome.schedule(ctx(), 0, 1) |> times() |> Enum.take(4) ==
             [-2000.0, -1500.0, -1000.0, -500.0]
  end

  test "two bars of count-in in 6/8 accent each bar" do
    metronome = Metronome.schedule(score(1), ctx(time_num: 6, time_den: 8), 0, 2)

    assert times(metronome) == [-3000.0, -2250.0, -1500.0, -750.0, 0.0, 750.0]
    assert accented(metronome) == [-3000.0, -1500.0, 0.0]
  end

  defp accented(metronome), do: for(%Click{accent?: true, at_ms: at} <- metronome.clicks, do: at)

  defp ctx(fields \\ []), do: struct(%Context{tempo_bpm: 120}, fields)

  defp score(bars), do: %{Score.new() | measures: for(_ <- 1..bars, do: Measure.new())}

  defp times(metronome), do: Enum.map(metronome.clicks, & &1.at_ms)
end
