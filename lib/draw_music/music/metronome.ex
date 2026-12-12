defmodule DrawMusic.Music.Metronome do
  @moduledoc """
  The clicks a recording plays along to, from a bar's start: a click on
  every felt beat (a dotted quarter in 6/8) to the score's end, or one bar
  on when the take starts there, following the score's tempo changes. A
  bar's first beat is accented; a pickup bar's beats are counted back from
  its barline, so it has no downbeat of its own.

  The count-in is whole bars at the exact tempo where the take starts,
  counted back from the first full bar's downbeat, so a pickup carries
  straight on from it. Past the last click the browser goes on at
  `beat_ms_after`.
  """

  alias DrawMusic.Music.{Click, Context, Duration, Score, TempoMap, Timeline}

  @enforce_keys [:clicks, :beat_ms_after, :beats_per_bar]
  defstruct [:clicks, :beat_ms_after, :beats_per_bar]

  @type t :: %__MODULE__{
          clicks: [Click.t()],
          beat_ms_after: float(),
          beats_per_bar: pos_integer()
        }

  # Clicks closer than this are the same click (float rounding).
  @same_click_ms 0.5
  @ms_per_minute 60_000
  @ms_per_second 1000

  @doc """
  The clicks for a take starting at `from_tick` (a bar's start) after
  `count_in_bars` bars of count-in.
  """
  @spec schedule(Score.t(), Context.t(), non_neg_integer(), 0..2) :: t()
  def schedule(%Score{} = score, %Context{} = ctx, from_tick, count_in_bars) do
    tempo_map = TempoMap.new(score, ctx)
    beat_ticks = Context.beam_group_ticks(ctx)
    beats_per_bar = div(Context.measure_ticks(ctx), beat_ticks)
    beats = beats(score, ctx, from_tick, beat_ticks)

    ms_from_start = fn tick ->
      TempoMap.seconds(tempo_map, from_tick, tick) * @ms_per_second
    end

    clicks =
      for {tick, accent?} <- beats do
        %Click{at_ms: ms_from_start.(tick), accent?: accent?}
      end

    {last_tick, _accent?} = List.last(beats)
    last_beat_ms = TempoMap.seconds(tempo_map, last_tick, last_tick + beat_ticks) * @ms_per_second

    count_in_beat_ms =
      @ms_per_minute * beat_ticks / (TempoMap.tempo_at(tempo_map, from_tick) * Duration.ppq())

    downbeat_ms = ms_from_start.(first_downbeat(ctx, from_tick))

    count_in =
      count_in(count_in_bars * beats_per_bar, beats_per_bar, count_in_beat_ms, downbeat_ms)

    %__MODULE__{
      clicks: count_in ++ clicks,
      beat_ms_after: last_beat_ms,
      beats_per_bar: beats_per_bar
    }
  end

  # How many bars it takes to reach `tick`.
  defp bars_to(ctx, tick) do
    Stream.iterate(1, &(&1 + 1))
    |> Enum.find(&(Context.span(ctx, &1) >= tick))
  end

  # `{tick, accent?}` for each beat from `from_tick` to the end of the
  # score, or of the bar starting at `from_tick` when that is later.
  defp beats(score, ctx, from_tick, beat_ticks) do
    bar_ticks = Context.measure_ticks(ctx)
    stop_tick = max(Timeline.end_tick(score, ctx), from_tick + bar_ticks)

    for {start_tick, capacity_ticks} <- Timeline.bars(bars_to(ctx, stop_tick), ctx),
        start_tick + capacity_ticks > from_tick,
        tick <- Enum.reverse((start_tick + capacity_ticks - beat_ticks)..start_tick//-beat_ticks),
        tick >= from_tick do
      {tick, tick == start_tick and capacity_ticks == bar_ticks}
    end
  end

  # Whole bars of beats counted back from the first downbeat, so a
  # pickup's own beats carry straight on from them; a beat the pickup
  # clicks itself (at the take's start or after) is left to it.
  defp count_in(beats, beats_per_bar, beat_ms, downbeat_ms) do
    for k <- beats..1//-1,
        at_ms = downbeat_ms - k * beat_ms,
        at_ms < -@same_click_ms do
      %Click{at_ms: at_ms, accent?: rem(k, beats_per_bar) == 0}
    end
  end

  # The first full bar's downbeat: `from_tick`, or the barline after a
  # pickup bar starting there.
  defp first_downbeat(ctx, from_tick) do
    bars = Timeline.bars(bars_to(ctx, from_tick + 1), ctx)
    {start_tick, capacity_ticks} = Timeline.bar_at(bars, from_tick)

    case capacity_ticks == Context.measure_ticks(ctx) do
      true -> start_tick
      false -> start_tick + capacity_ticks
    end
  end
end
