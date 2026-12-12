defmodule DrawMusicWeb.EditorSupport.KeyEntry do
  @moduledoc """
  Notes played on a MIDI keyboard, entered at the insertion cursor like
  step entry in notation software (see `plans/midi-input.md`).

  `edit/6` gives the edit for one key press, or one chord (keys pressed
  together), as a `DrawMusic.Music.Session.edit/2` function. The keys go
  into one part, the one chosen in the MIDI capture menu
  (`entry_part/2`):

    * each key is spelled in the key signature (`Pitch.spell/2`);
    * in a part on two staves, C4 (MIDI 60) and above go on the treble
      staff, the rest on the bass; a part on one staff takes them all on
      it; the keys on one staff make one chord (or one note);
    * a key outside the part's range refuses the whole chord;
    * the length is the palette's picked value (`picked/1`), or how long
      the keys were held, rounded to the nearest value from a whole note
      down to a 16th, dots allowed, at the tempo where they go (`held/2`);
    * with the palette on rests, a rest of that length goes on the part's
      top staff, whatever the keys;
    * Insert and Overlay apply as for a click (`Placing.place_pitches/7`),
      locked measures included, and a bar is added past the end.

  The edit reports the ids of what it placed, so the cursor can move on
  after it.
  """

  alias DrawMusic.Music.{Duration, Part, Pitch, TempoMap, Timeline}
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
  The edit entering `midis` (the keys, at least one) into `part` at tick
  `at_tick`, `length` long, as notes or, with `row_kind` `:rest`, as a
  rest; Insert mode if `insert?`. The editor always names a part
  (`entry_part/2`); a nil part, for a score with none, places on the
  first part's id with a grand staff's split.
  """
  @spec edit(
          [0..127, ...],
          entry_length(),
          :note | :rest,
          non_neg_integer(),
          boolean(),
          Part.t() | nil
        ) :: DrawMusic.Music.Session.edit()
  def edit([_ | _] = midis, length, row_kind, at_tick, insert?, part) do
    fn score, ctx, lock ->
      armed = armed(row_kind, length_at(length, score, ctx, at_tick))
      [top | _others] = kinds = part_staves(part)
      target = %{target_at(score, ctx, at_tick) | part_id: part && part.id, staff: top}
      enter(score, ctx, armed, target, staves(midis, ctx, kinds), insert?, lock)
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
  The part played keys go into: `chosen_id` if it is one of `parts`, else
  the first on a grand staff (a piano, say), else the first. Nil with no
  parts.
  """
  @spec entry_part([Part.t()], Ecto.UUID.t() | nil) :: Part.t() | nil
  def entry_part(parts, chosen_id) do
    Enum.find(parts, &(&1.id == chosen_id)) ||
      Enum.find(parts, &(&1.layout == :grand)) ||
      List.first(parts)
  end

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

  # A rest goes on the part's top staff (the target's) whatever was played.
  defp enter(score, ctx, %Armed{kind: :rest} = armed, target, _staves, insert?, lock) do
    with {:ok, score, id} <- Placing.place(score, ctx, armed, target, insert?, lock) do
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

  # The staves keys can go on: the part's own, or a grand staff's.
  defp part_staves(nil), do: [:treble, :bass]
  defp part_staves(%Part{} = part), do: Part.staves(part)

  defp spelled(keys, ctx), do: Enum.map(keys, &Pitch.spell(&1, ctx.sf))

  # The keys on each staff, spelled, lowest first, top staff first. On two
  # staves they split at middle C, and a staff with none is left out; on
  # one staff they are all on it.
  defp staves(midis, ctx, [top, bottom]) do
    {upper, lower} =
      midis |> Enum.uniq() |> Enum.sort() |> Enum.split_with(&(&1 >= @middle_c_midi))

    for {staff, keys} <- [{top, upper}, {bottom, lower}], keys != [] do
      {staff, spelled(keys, ctx)}
    end
  end

  defp staves(midis, ctx, [only]) do
    [{only, midis |> Enum.uniq() |> Enum.sort() |> spelled(ctx)}]
  end

  # The bar holding the tick, or the bar just after the last one for a tick
  # at the end (`Placing` adds that bar). The staff is set by the caller;
  # the step is not used.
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
