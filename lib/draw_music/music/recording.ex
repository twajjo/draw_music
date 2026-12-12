defmodule DrawMusic.Music.Recording do
  @moduledoc """
  A take recorded in time, written into one part (see
  `plans/midi-recording-design.md`):

    1. times in ms become ticks through the score's tempo map, from the
       bar the take started at (`from_tick`);
    2. starts and ends round to the grid, whose lines run from the
       barlines; a note lasts at least to the next grid line. A note up to
       half a grid step before `from_tick` starts there; an earlier one is
       dropped;
    3. keys outside the part's range are left out (`outside/2` counts
       them);
    4. a two-staff part splits the keys at middle C, a one-staff part
       takes them all;
    5. each staff's notes are voiced as MIDI import voices them
       (`DrawMusic.Music.Voicing`);
    6. they replace the part's notes and rests from `from_tick` to the end
       of the bar where the last note ends; other parts, and the part's
       later bars, are kept. Bars are added when the take runs past the
       end; notes crossing a barline are tied.
  """

  alias DrawMusic.Music.{
    Context,
    Duration,
    Editing,
    Entry,
    Part,
    Pitch,
    PlayedNote,
    Ranges,
    Score,
    TempoMap,
    Ties,
    Timeline,
    Voicing
  }

  @enforce_keys [:from_tick, :notes, :part, :grid_ticks]
  defstruct [:from_tick, :notes, :part, :grid_ticks]

  @type t :: %__MODULE__{
          from_tick: non_neg_integer(),
          notes: [PlayedNote.t()],
          part: Part.t(),
          grid_ticks: pos_integer()
        }

  @type grid :: :quarter | :eighth | :sixteenth

  @ms_per_second 1000

  @doc "A grid's step in ticks."
  @spec grid_ticks(grid()) :: pos_integer()
  def grid_ticks(grid) when grid in [:quarter, :eighth, :sixteenth], do: Duration.ticks(grid)

  @doc "How many of `notes` are keys outside `part`'s range."
  @spec outside([PlayedNote.t()], Part.t()) :: non_neg_integer()
  def outside(notes, %Part{} = part) do
    Enum.count(notes, &(not Ranges.midi_fits?(part, &1.midi)))
  end

  @doc """
  The score with the take written into its part, and the ids of the notes
  placed; `{:error, :nothing_played}` when no note is left to place.
  """
  @spec record(Score.t(), Context.t(), t()) ::
          {:ok, Score.t(), [Ecto.UUID.t()]}
          | {:error, :nothing_played | :before_start | :unrepresentable}
  def record(%Score{} = score, %Context{} = ctx, %__MODULE__{} = recording) do
    case gridded(score, ctx, recording) do
      [] -> {:error, :nothing_played}
      notes -> write(score, ctx, recording, notes)
    end
  end

  # The end of the bar holding the tick just before `tick`.
  defp bar_end(ctx, tick) do
    bars = Timeline.bars(bars_to(ctx, tick), ctx)
    {start, capacity} = Timeline.bar_at(bars, tick - 1)
    start + capacity
  end

  # How many bars it takes to reach `tick`.
  defp bars_to(ctx, tick) do
    Stream.iterate(1, &(&1 + 1))
    |> Enum.find(&(Context.span(ctx, &1) >= tick))
  end

  # `{midi, start, ticks}` on the grid, in range, from `from_tick` on. The
  # grid's lines run from the barlines (the pickup's end), so a pickup that
  # isn't a whole grid step doesn't shift it against the beat.
  defp gridded(score, ctx, %__MODULE__{from_tick: from_tick, grid_ticks: grid_ticks} = recording) do
    tempo_map = TempoMap.new(score, ctx)
    anchor_tick = ctx.pickup_ticks

    raw_tick = fn ms ->
      TempoMap.tick_at(tempo_map, from_tick, ms / @ms_per_second)
    end

    for %PlayedNote{} = note <- recording.notes,
        Ranges.midi_fits?(recording.part, note.midi),
        on_tick = raw_tick.(note.on_ms),
        on_tick >= from_tick - grid_ticks / 2 do
      start_tick = max(from_tick, nearest_line(on_tick, anchor_tick, grid_ticks))
      end_tick = nearest_line(raw_tick.(note.off_ms), anchor_tick, grid_ticks)
      shortest_end_tick = next_line(start_tick, anchor_tick, grid_ticks)
      {note.midi, start_tick, max(end_tick, shortest_end_tick) - start_tick}
    end
  end

  defp kept?(%Entry{event: event, start: start}, part_id, from_tick, to_tick) do
    event.part_id != part_id or start < from_tick or start >= to_tick
  end

  # The grid line nearest `tick`, on a grid through `anchor_tick`.
  defp nearest_line(tick, anchor_tick, grid_ticks) do
    anchor_tick + round((tick - anchor_tick) / grid_ticks) * grid_ticks
  end

  # The first grid line after `tick`: the shortest a note may end.
  defp next_line(tick, anchor_tick, grid_ticks) do
    anchor_tick + (Integer.floor_div(tick - anchor_tick, grid_ticks) + 1) * grid_ticks
  end

  # The keys on each of the part's staves.
  defp staves(notes, %Part{} = part) do
    case Part.staves(part) do
      [top, bottom] ->
        {upper, lower} =
          Enum.split_with(notes, fn {midi, _start, _ticks} -> midi >= Pitch.middle_c() end)

        [{top, upper}, {bottom, lower}]

      [only] ->
        [{only, notes}]
    end
  end

  # The part's bars from `from_tick` to the take's last bar, replaced.
  defp write(score, ctx, %__MODULE__{from_tick: from_tick, part: part}, notes) do
    last_tick =
      notes
      |> Enum.map(fn {_midi, start, ticks} -> start + ticks end)
      |> Enum.max()

    to_tick = bar_end(ctx, last_tick)

    entries =
      Enum.flat_map(staves(notes, part), fn {staff, keys} ->
        Voicing.entries(keys, staff, ctx.sf, part.id)
      end)

    kept = Enum.filter(Timeline.flatten(score, ctx), &kept?(&1, part.id, from_tick, to_tick))

    with {:ok, score} <- Timeline.rebar(score, ctx, kept ++ entries) do
      score =
        score
        |> Editing.fill_rests(ctx)
        |> then(&Ties.prune(&1, ctx))

      {:ok, score, Enum.map(entries, & &1.event.id)}
    end
  end
end
