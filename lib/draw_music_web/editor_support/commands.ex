defmodule DrawMusicWeb.EditorSupport.Commands do
  @moduledoc """
  The edits behind the editor's gestures, menus and keys, each built as a
  function of `(score, ctx)` for `DrawMusic.Music.Session.edit/2`, or of
  `(score, ctx, lock)` for those that move music in time in Insert mode
  (deleting, pasting, lengthening), which stop at the locked measures'
  walls (`DrawMusic.Music.MeasureLock.wall_at/4`). Event
  params come from the browser: names are only looked up, never turned into
  atoms.
  """

  alias DrawMusic.Music.{
    Clipboard,
    Duration,
    Editing,
    Entry,
    MeasureLock,
    Note,
    Pitch,
    Staves,
    TempoEditing,
    Timeline
  }

  alias DrawMusicWeb.EditorSupport.{Armed, Arming, Placing}
  alias DrawMusicWeb.EditorSupport.ContextMenu

  @typedoc "An edit for `DrawMusic.Music.Session.edit/2`."
  @type edit :: DrawMusic.Music.Session.edit()

  # {scale steps, semitones} of the intervals offered in the menu.
  @intervals %{
    "m2" => {1, 1},
    "M2" => {1, 2},
    "m3" => {2, 3},
    "M3" => {2, 4},
    "P4" => {3, 5},
    "A4" => {3, 6},
    "P5" => {4, 7},
    "m6" => {5, 8},
    "M6" => {5, 9},
    "m7" => {6, 10},
    "M7" => {6, 11},
    "P8" => {7, 12}
  }
  @octave Map.fetch!(@intervals, "P8")

  @doc """
  Turns the given notes into `chord`, each built on the lowest note of the
  chord it belongs to. Gives the new chords' ids.
  """
  @spec chordify([Ecto.UUID.t()], Armed.chord()) :: edit()
  def chordify(ids, chord) do
    fn score, ctx ->
      Editing.chordify(score, ctx, ids, &Placing.chord_pitches(ctx, chord, {&1, &2}))
    end
  end

  @doc """
  Deletes the given notes, rests and tempo changes. In Overlay mode nothing
  else moves: the gap notes and rests leave shows as rests. In Insert mode
  later music on each staff moves left to close it. Tempo changes never
  move anything.
  """
  @spec delete([Ecto.UUID.t()], boolean()) :: edit()
  def delete(ids, insert?) do
    fn score, ctx, lock ->
      tempo_ids = MapSet.new(TempoEditing.ids(score))
      {tempos, events} = Enum.split_with(ids, &(&1 in tempo_ids))
      delete_events(TempoEditing.remove(score, tempos), ctx, events, insert?, lock)
    end
  end

  @doc """
  Drops dragged notes `steps` scale steps away, with `alter` if a modifier
  was held. Gives their ids.
  """
  @spec drop([Ecto.UUID.t()], integer(), -2..2 | nil) :: edit()
  def drop(ids, steps, alter) do
    fn score, ctx ->
      with {:ok, score} <- Editing.move_steps(score, ctx, ids, steps),
           {:ok, score} <- maybe_alter(score, ctx, ids, alter) do
        {:ok, score, ids}
      end
    end
  end

  @doc """
  Drops one note on `step` of `staff`, which may be the other staff, with
  `alter` if a modifier was held. Gives the note's id (new if it changed staff).
  """
  @spec drop_on_staff(Ecto.UUID.t(), Note.staff(), integer(), -2..2 | nil) :: edit()
  def drop_on_staff(id, staff, step, alter) do
    fn score, ctx ->
      with {:ok, score, id} <- Editing.move_to_staff(score, ctx, id, staff, step),
           {:ok, score} <- maybe_alter(score, ctx, [id], alter) do
        {:ok, score, [id]}
      end
    end
  end

  @doc """
  The edit a context-menu item makes. `menu` holds the right-clicked `id`,
  the `ids` it acts on and the clicked `step`; `insert?` is Insert mode.
  """
  # Split, length, dot and make-rest act on the right-clicked note's whole
  # chord, which must stay one chord.
  @spec menu(String.t(), map(), ContextMenu.t(), boolean()) :: edit()
  def menu("split", _params, menu, _insert?) do
    &Editing.split(&1, &2, Editing.chord_ids(&1, &2, menu.id))
  end

  def menu("set_value", %{"value" => name}, menu, insert?) do
    case Arming.value(name) do
      nil -> refused(:unrepresentable)
      value -> lengthen(menu.id, value, 0, insert?)
    end
  end

  def menu("toggle_menu_dot", _params, menu, insert?) do
    lengthen(menu.id, nil, :toggle, insert?)
  end

  def menu("to_rest", _params, menu, _insert?) do
    &Editing.to_rest(&1, &2, Editing.chord_ids(&1, &2, menu.id))
  end

  def menu("to_note", _params, %{step: step} = menu, _insert?) when is_integer(step) do
    &Editing.to_note(&1, &2, menu.id, step, Pitch.in_key(step, &2.sf))
  end

  def menu("tie_next", _params, menu, _insert?), do: &tie_next(&1, &2, menu.id)

  # A diatonic third above the chord's top note or below its bottom one.
  def menu("add_third_above", _params, menu, _insert?) do
    &Editing.add_to_chord(&1, &2, menu.id, 2)
  end

  def menu("add_third_below", _params, menu, _insert?) do
    &Editing.add_to_chord(&1, &2, menu.id, -2)
  end

  def menu("untie", _params, menu, _insert?) do
    fn score, _ctx -> {:ok, Editing.untie(score, menu.id)} end
  end

  def menu("menu_delete", _params, menu, insert?), do: delete(menu.ids, insert?)
  def menu("reverse", _params, menu, _insert?), do: &Editing.reverse(&1, &2, menu.ids)

  def menu("transpose", %{"by" => by, "dir" => dir} = params, menu, _insert?) do
    transpose(menu.ids, by, dir, params["interval"])
  end

  # "Put on the treble staff" / "… bass staff": the notes keep their pitch.
  def menu("put_on_staff", %{"staff" => name}, menu, _insert?) do
    case Placing.staff(name) do
      nil -> refused(:not_found)
      staff -> &Editing.put_on_staff(&1, &2, menu.ids, staff)
    end
  end

  def menu(_event, _params, _menu, _insert?), do: refused(:not_found)

  @doc """
  Pastes a clipboard at absolute tick `at` (where the selection starts, or
  the cursor), as `insert?` says, onto the staves the clipboard covers:

    * Insert: each of those staves first makes room, so existing music
      from `at` on, the selection `ids` included, moves right.
    * Overlay: the selection `ids` goes (leaving rests, as Delete does in
      Overlay), then the clipboard's length from `at` is cleared, so the
      paste replaces what was there and nothing moves.
  """
  @spec paste(Clipboard.t(), non_neg_integer(), boolean(), [Ecto.UUID.t()]) :: edit()
  def paste(clipboard, at, insert?, ids) do
    length =
      clipboard.entries
      |> Enum.map(&(&1.start + &1.ticks))
      |> Enum.max(fn -> 0 end)

    staves =
      clipboard.entries
      |> Enum.map(&Staves.of_event(&1.event))
      |> Enum.uniq()

    fn score, ctx, lock ->
      wall = MeasureLock.wall_at(lock, score, ctx, at)

      with {:ok, score} <- make_room_to_paste(score, ctx, insert?, ids, staves, at, length, wall) do
        Editing.paste(score, ctx, clipboard, at)
      end
    end
  end

  @doc """
  Gives the notes among `ids` the accidental `alter`; rests among them are
  left alone.
  """
  @spec set_alter([Ecto.UUID.t()], -2..2) :: edit()
  def set_alter(ids, alter) do
    fn score, ctx ->
      notes = for %Note{id: id} <- events(score, ctx, ids), do: id
      Editing.set_alter(score, ctx, notes, alter)
    end
  end

  @doc """
  Moves the selection `ids` whole past the item beside it, `:earlier` or
  `:later` (`Editing.step/4`). With measures locked, it stays on its side
  of the run's edges: a move that would take it into or out of the run is
  refused (`:locked_edge`). Gives the ids, to keep them selected.
  """
  @spec step([Ecto.UUID.t()], :earlier | :later) :: edit()
  def step(ids, direction) do
    fn score, ctx, lock ->
      bounds = MeasureLock.bounds_at(lock, score, ctx, span(score, ctx, ids) |> elem(0))

      with {:ok, moved, ids} <- Editing.step(score, ctx, ids, direction),
           :ok <- within(span(moved, ctx, ids), bounds) do
        {:ok, moved, ids}
      end
    end
  end

  @doc """
  Dots the notes and rests `ids`, or takes the dots off if they all have
  one already.
  """
  @spec toggle_dots([Ecto.UUID.t()]) :: edit()
  def toggle_dots(ids) do
    fn score, ctx ->
      events = events(score, ctx, ids)

      dots =
        case Enum.all?(events, &(&1.dots > 0)) do
          true -> 0
          false -> 1
        end

      Editing.set_dots(score, ctx, Enum.map(events, & &1.id), dots)
    end
  end

  @doc """
  Moves notes up or down (`dir`) by a scale `"step"`, `"semitone"`,
  `"octave"` or a named `"interval"` (m2 … P8).
  """
  @spec transpose([Ecto.UUID.t()], String.t(), String.t()) :: edit()
  @spec transpose([Ecto.UUID.t()], String.t(), String.t(), String.t() | nil) :: edit()
  def transpose(ids, by, dir, interval \\ nil) do
    sign = sign(dir)

    case {by, Map.get(@intervals, interval)} do
      {"step", _} -> &Editing.move_steps(&1, &2, ids, sign)
      # An exact octave keeps each note's accidental.
      {"octave", _} -> by_interval(ids, @octave, sign)
      {"semitone", _} -> &Editing.transpose_chromatic(&1, &2, ids, sign)
      {"interval", {_steps, _semitones} = interval} -> by_interval(ids, interval, sign)
      _ -> refused(:not_found)
    end
  end

  defp by_interval(ids, {steps, semitones}, sign) do
    &Editing.transpose_interval(&1, &2, ids, steps * sign, semitones * sign)
  end

  defp delete_events(score, _ctx, [], _insert?, _lock), do: {:ok, score}

  defp delete_events(score, ctx, ids, false = _insert?, _lock),
    do: Editing.remove(score, ctx, ids)

  # Insert closes the gap, up to the wall the first deleted item meets.
  defp delete_events(score, ctx, ids, true = _insert?, lock) do
    wanted = MapSet.new(ids)
    starts = for entry <- Timeline.flatten(score, ctx), entry.event.id in wanted, do: entry.start
    wall = if starts == [], do: nil, else: MeasureLock.wall_at(lock, score, ctx, Enum.min(starts))
    Editing.delete(score, ctx, ids, wall)
  end

  # The notes and rests among `ids`, in score order.
  defp events(score, ctx, ids) do
    wanted = MapSet.new(ids)
    for %{event: event} <- Timeline.flatten(score, ctx), event.id in wanted, do: event
  end

  defp find(list, fun, reason) do
    case Enum.find(list, fun) do
      nil -> {:error, reason}
      found -> {:ok, found}
    end
  end

  defp fit_length(score, ctx, entry, value, dots, insert?, lock) do
    extra = Duration.ticks(value, dots) - entry.ticks

    with {:ok, score} <- make_room(score, ctx, entry, extra, insert?, lock) do
      Editing.set_value(score, ctx, Editing.chord_ids(score, ctx, entry.event.id), value, dots)
    end
  end

  defp follows?(entry, from) do
    entry.start == from.start + from.ticks and
      Staves.of_event(entry.event) == Staves.of_event(from.event) and
      Note.midi(entry.event) == Note.midi(from.event)
  end

  defp insert_on(score, _ctx, [], _at, _length, _wall), do: {:ok, score}

  defp insert_on(score, ctx, [staff | rest], at, length, wall) do
    with {:ok, score} <- Editing.insert_time(score, ctx, at, length, staff, wall) do
      insert_on(score, ctx, rest, at, length, wall)
    end
  end

  # Sets a new length (or toggles the dot); in Insert mode a longer length
  # first moves later music on that staff right to make room.
  defp lengthen(id, value, dots, insert?) do
    fn score, ctx, lock ->
      case Enum.find(Timeline.flatten(score, ctx), &(&1.event.id == id)) do
        nil ->
          {:error, :not_found}

        entry ->
          set_length(
            score,
            ctx,
            entry,
            value || entry.event.value,
            new_dots(entry, dots),
            insert?,
            lock
          )
      end
    end
  end

  defp make_room(score, ctx, entry, extra, true = _insert?, lock) when extra > 0 do
    wall = MeasureLock.wall_at(lock, score, ctx, entry.start)
    staff = Staves.of_event(entry.event)
    Editing.insert_time(score, ctx, entry.start + entry.ticks, extra, staff, wall)
  end

  defp make_room(score, _ctx, _entry, _extra, _insert?, _lock), do: {:ok, score}

  # Before a paste: Insert makes room on each staff; Overlay takes the
  # selection out and clears the clipboard's time.
  # (`wall`: where Insert must stop, for locked measures.)
  defp make_room_to_paste(score, ctx, true = _insert?, _ids, staves, at, length, wall) do
    insert_on(score, ctx, staves, at, length, wall)
  end

  defp make_room_to_paste(score, ctx, false = _insert?, ids, staves, at, length, _wall) do
    with {:ok, score} <- delete_events(score, ctx, ids, false, nil) do
      Editing.clear_time(score, ctx, at, at + length, staves)
    end
  end

  defp maybe_alter(score, _ctx, _ids, nil), do: {:ok, score}
  defp maybe_alter(score, ctx, ids, alter), do: Editing.set_alter(score, ctx, ids, alter)

  defp new_dots(%{event: %{dots: 0}}, :toggle), do: 1
  defp new_dots(_entry, :toggle), do: 0
  defp new_dots(_entry, dots), do: dots

  defp refused(reason), do: fn _score, _ctx -> {:error, reason} end

  # A 256th takes no dot, a 128th one more at most.
  defp set_length(score, ctx, entry, value, dots, insert?, lock) do
    case Duration.dots_allowed?(value, dots) do
      true -> fit_length(score, ctx, entry, value, dots, insert?, lock)
      false -> {:error, :unrepresentable}
    end
  end

  defp sign("down"), do: -1
  defp sign(_up), do: 1

  # The first tick and the end of the notes and rests `ids`.
  defp span(score, ctx, ids) do
    wanted = MapSet.new(ids)
    entries = for entry <- Timeline.flatten(score, ctx), entry.event.id in wanted, do: entry

    case entries do
      [] ->
        {0, 0}

      entries ->
        {Enum.min(Enum.map(entries, & &1.start)), Enum.max(Enum.map(entries, &Entry.end_tick/1))}
    end
  end

  # Ties a note to the note of the same pitch that starts where it ends.
  defp tie_next(score, ctx, id) do
    notes = for %{kind: :note} = entry <- Timeline.flatten(score, ctx), do: entry

    with {:ok, from} <- find(notes, &(&1.event.id == id), :not_found),
         {:ok, to} <- find(notes, &follows?(&1, from), :not_tieable) do
      Editing.tie(score, ctx, id, to.event.id)
    end
  end

  # Whether a span stays inside the bounds a lock gives it.
  defp within(_span, nil), do: :ok
  defp within({from, _to}, {low, _high}) when from < low, do: {:error, :locked_edge}

  defp within({_from, to}, {_low, high}) when is_integer(high) and to > high,
    do: {:error, :locked_edge}

  defp within(_span, _bounds), do: :ok
end
