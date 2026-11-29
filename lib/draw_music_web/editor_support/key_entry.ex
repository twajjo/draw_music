defmodule DrawMusicWeb.EditorSupport.KeyEntry do
  @moduledoc """
  Notes played on a MIDI keyboard, entered at the insertion cursor like
  step entry in notation software (see `plans/midi-input.md`).

  `edit/5` gives the edit for one key press, or one chord (keys pressed
  together), as a `DrawMusic.Music.Session.edit/2` function:

    * each key is spelled in the key signature (`Pitch.spell/2`);
    * C4 (MIDI 60) and above go on the treble staff, the rest on the bass;
      the keys on one staff make one chord (or one note);
    * the length is the palette's picked value (`picked/1`), or how long
      the keys were held, rounded to the nearest value from a whole note
      down to a 16th, dots allowed, at the tempo where they go (`held/2`);
    * with the palette on rests, a rest of that length goes on the treble
      staff, whatever the keys;
    * Insert and Overlay apply as for a click (`Placing.place_pitches/7`),
      locked measures included, and a bar is added past the end.

  The edit reports the ids of what it placed, so the cursor can move on
  after it.
  """

  alias DrawMusic.Music.{Duration, Pitch, TempoMap, Timeline}
  alias DrawMusicWeb.EditorSupport.{Armed, PlacementTarget, Placing}

  @middle_c_midi 60
  @ms_per_minute to_timeout(minute: 1)

  # The lengths a held key rounds to, longest first: a whole note down to a
  # 16th, dotted or not (a dotted whole is longer than a whole, so not).
  @held_lengths [
    {:whole, 0},
    {:half, 1},
    {:half, 0},
    {:quarter, 1},
    {:quarter, 0},
    {:eighth, 1},
    {:eighth, 0},
    {:sixteenth, 1},
    {:sixteenth, 0}
  ]

  @typedoc "How long the entry is: the picked value, or how long the keys were held."
  @type entry_length() ::
          {:picked, {Duration.value(), 0..2}} | {:held, held_ms :: non_neg_integer()}

  @doc """
  The edit entering `midis` (the keys, at least one) at tick `at_tick`,
  `length` long, as notes or, with `row_kind` `:rest`, as a rest; Insert
  mode if `insert?`.
  """
  @spec edit([0..127, ...], entry_length(), :note | :rest, non_neg_integer(), boolean()) ::
          DrawMusic.Music.Session.edit()
  def edit([_ | _] = midis, length, row_kind, at_tick, insert?) do
    fn score, ctx, lock ->
      armed = armed(row_kind, length_at(length, score, ctx, at_tick))
      target = target_at(score, ctx, at_tick)
      enter(score, ctx, armed, target, staves(midis, ctx), insert?, lock)
    end
  end

  @doc """
  How long played keys are entered: as held when the length rule is
  `:held` and the browser timed them, else the palette's picked value.
  """
  @spec entry_length(:picked | :held, Armed.t() | nil, non_neg_integer() | nil) :: entry_length()
  def entry_length(:held, _armed, held_ms) when is_integer(held_ms), do: {:held, held_ms}
  def entry_length(_rule, armed, _held_ms), do: {:picked, picked(armed)}

  @doc """
  The value and dots a held key is entered as: `held_ms` at `bpm` quarter
  notes a minute, rounded to the nearest of a whole note down to a 16th.
  """
  @spec held(non_neg_integer(), pos_integer()) :: {Duration.value(), 0..1}
  def held(held_ms, bpm) do
    held_ticks = held_ms * bpm * Duration.ppq() / @ms_per_minute

    Enum.min_by(@held_lengths, fn {value, dots} ->
      abs(Duration.ticks(value, dots) - held_ticks)
    end)
  end

  @doc "The palette's picked value and dots, or a quarter when nothing with a length is picked."
  @spec picked(Armed.t() | nil) :: {Duration.value(), 0..2}
  def picked(%Armed{kind: kind, value: value, dots: dots}) when kind in [:note, :rest, :chord],
    do: {value, dots}

  def picked(_armed), do: {:quarter, 0}

  defp armed(row_kind, {value, dots}) do
    %Armed{kind: if(row_kind == :rest, do: :rest, else: :note), value: value, dots: dots}
  end

  # A rest goes on the treble staff whatever was played.
  defp enter(score, ctx, %Armed{kind: :rest} = armed, target, _staves, insert?, lock) do
    with {:ok, score, id} <-
           Placing.place(score, ctx, armed, %{target | staff: :treble}, insert?, lock) do
      {:ok, score, [id]}
    end
  end

  defp enter(score, ctx, armed, target, staves, insert?, lock) do
    Enum.reduce_while(staves, {:ok, score, []}, fn {staff, pitches}, {:ok, score, ids} ->
      target = %{target | staff: staff}

      case Placing.place_pitches(score, ctx, armed, target, pitches, insert?, lock) do
        {:ok, score, placed} -> {:cont, {:ok, score, ids ++ List.wrap(placed)}}
        {:error, reason} -> {:halt, {:error, reason}}
      end
    end)
  end

  defp length_at({:picked, value_and_dots}, _score, _ctx, _at_tick), do: value_and_dots

  defp length_at({:held, held_ms}, score, ctx, at_tick) do
    held(held_ms, TempoMap.bpm_at(TempoMap.new(score, ctx), at_tick))
  end

  # The keys on each staff, spelled, lowest first; a staff with none is left out.
  defp staves(midis, ctx) do
    {treble, bass} =
      midis |> Enum.uniq() |> Enum.sort() |> Enum.split_with(&(&1 >= @middle_c_midi))

    for {staff, keys} <- [treble: treble, bass: bass], keys != [] do
      {staff, Enum.map(keys, &Pitch.spell(&1, ctx.sf))}
    end
  end

  # The bar holding the tick, or the bar just after the last one for a tick
  # at the end (`Placing` adds that bar). The step is not used.
  defp target_at(score, ctx, at_tick) do
    bars = Timeline.bars(score, ctx)

    {measure, offset} =
      bars
      |> Enum.with_index()
      |> Enum.find_value({length(bars), 0}, fn {{start, capacity}, index} ->
        at_tick >= start and at_tick < start + capacity and {index, at_tick - start}
      end)

    %PlacementTarget{measure: measure, offset: offset, staff: :treble, step: 0}
  end
end
