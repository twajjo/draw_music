defmodule DrawMusicWeb.EditorSupport.Placing do
  @moduledoc """
  Placing the armed palette item where the user clicked.

  `parse/1` validates a `place` event's params (they come from the
  browser) into a `DrawMusicWeb.EditorSupport.PlacementTarget`; `place/5`
  composes the `Editing` calls for a note, rest or chord, first making room
  in Insert mode; `place_pitches/7` does the same for given pitches.
  """

  alias DrawMusic.Music.{
    Chords,
    Context,
    Duration,
    Editing,
    MeasureLock,
    Pitch,
    Placement,
    Score,
    Staves,
    Timeline
  }

  alias DrawMusicWeb.EditorSupport.{Armed, PlacementTarget}

  @staves %{"treble" => :treble, "bass" => :bass}

  @doc """
  The pitches of `chord` built on the note `{step, alter}`: a quality has it
  as its root; a scale degree is the key's chord on that degree, in the
  note's octave.
  """
  @spec chord_pitches(Context.t(), Armed.chord(), {integer(), -2..2}) ::
          {:ok, [{integer(), -2..2}]} | {:error, :out_of_range}
  def chord_pitches(_ctx, {:quality, quality}, {step, alter}) do
    Chords.build(step, alter, quality)
  end

  def chord_pitches(ctx, {:degree, degree}, {step, _alter}) do
    {tonic, _pc} = Pitch.tonic(ctx.sf, ctx.mode)
    root_letter = Integer.mod(tonic + degree - 1, Pitch.steps_per_octave())
    Chords.diatonic(ctx.sf, ctx.mode, Pitch.step(root_letter, Pitch.octave(step)))
  end

  @doc """
  The target of a `place` event, or `:error` for anything malformed. The
  staff is named by its key (`DrawMusic.Music.Staves.key/1`); `alter` is
  nil unless the user held a modifier.
  """
  @spec parse(map()) :: {:ok, PlacementTarget.t()} | :error
  def parse(params) do
    with {:ok, measure} <- non_neg(params["measure"]),
         {:ok, offset} <- non_neg(params["offset"]),
         {:ok, {part_id, staff}} <- Staves.parse_key(params["staff"]),
         {:ok, step} <- int(params["step"]),
         {:ok, alter} <- optional_alter(params["alter"]) do
      {:ok,
       %PlacementTarget{
         measure: measure,
         offset: offset,
         part_id: part_id,
         staff: staff,
         step: step,
         alter: alter
       }}
    else
      _ -> :error
    end
  end

  @doc """
  Places `armed` at `target`. The alteration is the user's modifier, else
  the palette's accidental, else the key's. Like typing in a text editor:
  in Insert mode the item lands without leaving a gap
  (`Editing.insert_point/4`: in front of the note or rest it's put before,
  the rests that end the piece included)
  and everything after it on the staff moves right; in Overlay it replaces
  the time it covers. Either way it may run over a bar line. A target in
  the bar just after the last one (the browser sends that for a click
  after the last bar's music) adds that bar first.

  With measures locked (`lock`), Insert moves music only up to the wall the
  placing meets (`MeasureLock.wall_at/4`): what would be pushed past it is
  refused or dropped, as the lock says.
  """
  @spec place(
          Score.t(),
          Context.t(),
          Armed.t(),
          PlacementTarget.t(),
          boolean(),
          MeasureLock.t() | nil
        ) :: {:ok, Score.t(), Ecto.UUID.t() | [Ecto.UUID.t()]} | {:error, Editing.reason()}
  def place(
        %Score{} = score,
        %Context{} = ctx,
        %Armed{} = armed,
        %PlacementTarget{} = target,
        insert?,
        lock \\ nil
      ) do
    with {:ok, score, target} <- prepare(score, ctx, armed, target, insert?, lock) do
      put(score, ctx, armed, placement(armed, target, insert?), target)
    end
  end

  @doc """
  Places notes of the given pitches (`{step, alter}`, already spelled) as
  one chord, or one note, at `target` (its own step and alter aren't
  used), as long as `armed`'s value and dots, as `place/5` does: room made
  in Insert, the time covered replaced in Overlay, a bar added past the
  end. For a keyboard's keys (`DrawMusicWeb.EditorSupport.KeyEntry`).
  """
  @spec place_pitches(
          Score.t(),
          Context.t(),
          Armed.t(),
          PlacementTarget.t(),
          [{integer(), -2..2}, ...],
          boolean(),
          MeasureLock.t() | nil
        ) :: {:ok, Score.t(), Ecto.UUID.t() | [Ecto.UUID.t()]} | {:error, Editing.reason()}
  def place_pitches(
        score,
        ctx,
        %Armed{} = armed,
        %PlacementTarget{} = target,
        pitches,
        insert?,
        lock \\ nil
      ) do
    with {:ok, score, target} <- prepare(score, ctx, armed, target, insert?, lock) do
      placement = placement(armed, target, insert?)

      case pitches do
        [{step, alter}] ->
          Editing.place_note(score, ctx, target.measure, %{placement | step: step, alter: alter})

        pitches ->
          Editing.place_chord(score, ctx, target.measure, placement, pitches)
      end
    end
  end

  @doc "The staff a browser names, or nil."
  @spec staff(term()) :: :treble | :bass | nil
  def staff(name), do: Map.get(@staves, name)

  # The bar after the last one is added; any other bar must exist already.
  defp bar_for(%Score{measures: measures} = score, ctx, %PlacementTarget{measure: measure})
       when measure == length(measures) do
    Editing.append_measure(score, ctx)
  end

  defp bar_for(score, _ctx, _target), do: {:ok, score}

  defp int(n) when is_integer(n), do: {:ok, n}

  defp int(s) when is_binary(s) do
    case Integer.parse(s) do
      {n, ""} -> {:ok, n}
      _ -> :error
    end
  end

  defp int(_value), do: :error

  defp landing(score, _ctx, target, start, false = _insert?), do: {:ok, score, target, start}

  # Music ending at the last bar line lands in a new bar after it.
  defp landing(score, ctx, target, start, true) do
    at = Editing.insert_point(score, ctx, staff_of(score, target), start)

    with {:ok, score} <- room_after(score, ctx, at) do
      {index, {bar_start, _capacity}} =
        score
        |> Timeline.bars(ctx)
        |> Enum.with_index()
        |> Enum.find_value(fn {{bar_start, capacity} = bar, index} ->
          at >= bar_start and at < bar_start + capacity and {index, bar}
        end)

      {:ok, score, %{target | measure: index, offset: at - bar_start}, at}
    end
  end

  defp make_room(score, _ctx, _armed, _target, _start, false, _lock), do: {:ok, score}

  defp make_room(score, ctx, armed, target, start, true, lock) do
    ticks = Duration.ticks(armed.value, armed.dots)
    wall = MeasureLock.wall_at(lock, score, ctx, start)
    Editing.insert_time(score, ctx, start, ticks, staff_of(score, target), wall)
  end

  defp non_neg(value) do
    case int(value) do
      {:ok, n} when n >= 0 -> {:ok, n}
      _ -> :error
    end
  end

  defp optional_alter(nil), do: {:ok, nil}

  defp optional_alter(value) do
    case int(value) do
      {:ok, alter} when alter in -2..2 -> {:ok, alter}
      _ -> :error
    end
  end

  defp pitch(ctx, armed, %PlacementTarget{step: step, alter: alter}) do
    {step, alter || armed.alter || Pitch.in_key(step, ctx.sf)}
  end

  # Placing at `target` may run over a bar line; Overlay replaces what it
  # covers.
  defp placement(armed, target, insert?) do
    %Placement{
      part_id: target.part_id,
      staff: target.staff,
      offset: target.offset,
      value: armed.value,
      dots: armed.dots,
      cross_bar: true,
      overwrite: not insert?
    }
  end

  # The bar added if the target is just past the end, and in Insert the
  # landing found and room made: the target to place at.
  defp prepare(score, ctx, armed, target, insert?, lock) do
    with :ok <- staff_in(score, target),
         {:ok, score} <- bar_for(score, ctx, target),
         {:ok, start} <- start_of(score, ctx, target),
         {:ok, score, target, start} <- landing(score, ctx, target, start, insert?),
         {:ok, score} <- make_room(score, ctx, armed, target, start, insert?, lock) do
      {:ok, score, target}
    end
  end

  defp put(score, ctx, %Armed{kind: :note} = armed, placement, target) do
    {step, alter} = pitch(ctx, armed, target)
    Editing.place_note(score, ctx, target.measure, %{placement | step: step, alter: alter})
  end

  defp put(score, ctx, %Armed{kind: :rest}, placement, target) do
    Editing.place_rest(score, ctx, target.measure, placement)
  end

  defp put(score, ctx, %Armed{kind: :chord, chord: chord} = armed, placement, target) do
    with {:ok, pitches} <- chord_pitches(ctx, chord, pitch(ctx, armed, target)) do
      Editing.place_chord(score, ctx, target.measure, placement, pitches)
    end
  end

  defp put(_score, _ctx, _armed, _placement, _target), do: {:error, :not_found}

  defp room_after(score, ctx, at) do
    if at < Timeline.end_tick(score, ctx),
      do: {:ok, score},
      else: Editing.append_measure(score, ctx)
  end

  # Only a staff the score has can be placed on.
  defp staff_in(score, target) do
    case staff_of(score, target) in Staves.of(score) do
      true -> :ok
      false -> {:error, :not_found}
    end
  end

  # The staff the target is on: its part's (the first part's when it names
  # none, as MIDI entry does).
  defp staff_of(score, %PlacementTarget{part_id: nil, staff: kind}) do
    {Staves.first_part_id(score), kind}
  end

  defp staff_of(_score, %PlacementTarget{part_id: part_id, staff: kind}), do: {part_id, kind}

  defp start_of(score, ctx, %PlacementTarget{measure: measure, offset: offset}) do
    case Enum.at(Timeline.bars(score, ctx), measure) do
      {start, _capacity} -> {:ok, start + offset}
      nil -> {:error, :no_such_measure}
    end
  end
end
