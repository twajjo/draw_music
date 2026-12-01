defmodule DrawMusic.Music.StaffCrossing do
  @moduledoc """
  Which staff a moved note belongs on, and moving it there.

  Each staff keeps the notes on its own half of the gap between the staves,
  so a left-hand or right-hand part can reach a few ledger lines past middle
  C without changing staff. The gap is 8 staff spaces (`Staff`), so its
  middle is 4 spaces, 8 steps, from each staff: the treble staff keeps notes
  down to D3 (step 22), the bass staff up to B4 (step 34), each on its fourth
  ledger line. A note moved past
  that belongs on the other staff. (The editor's drag preview splits the gap
  the same way, so a dragged note lands where it is shown.)

  A note can also be put on either staff on purpose (`restaff_all/4`, the
  menu's "Put on the treble staff"), at any pitch.

  A note only ever moves among its own part's staves (`staves`, the
  score's, `DrawMusic.Music.Staves.of/1`): a grand part's treble and bass.
  A note of a one-staff part (a flute's treble) stays on its staff, on
  ledger lines, however far it goes, and is never put on a staff its part
  doesn't have.

  A note moved to the other staff keeps its time, length, dots and pitch.
  There it joins a note on that staff of its part that starts and ends
  with it as a chord (in that note's voice), or else goes in the lowest
  voice where no note overlaps it; rests in that voice under it give way. These are plain functions over
  timeline entries (`DrawMusic.Music.Timeline.flatten/2`); `Editing`
  rebuilds the score from what they return.
  """

  alias DrawMusic.Music.{Entry, Note, Staves}

  # The lowest step the treble staff keeps (D3) and the highest the bass
  # staff keeps (B4): the middle of the gap, as above.
  @treble_lowest 22
  @bass_highest 34

  @typedoc "Why a note can't go to the other staff."
  @type error :: {:error, :duplicate | :overlap}

  @doc """
  Moves the note `id` among `entries` to its part's `staff` (nothing
  changes if it is already there, or if its part has no such staff among
  `staves`). `{:error, :duplicate}` if the chord it would join already has
  its pitch; `{:error, :overlap}` if no voice has room for it.
  """
  @spec restaff([Entry.t()], Ecto.UUID.t(), Note.staff(), [Staves.t()]) ::
          {:ok, [Entry.t()]} | error()
  def restaff(entries, id, staff, staves) do
    case Enum.split_with(entries, &(&1.event.id == id)) do
      {[%Entry{kind: :note, event: %{staff: ^staff}}], _others} ->
        {:ok, entries}

      {[%Entry{kind: :note} = moving], others} ->
        within_part(entries, {moving, others}, staff, staves)

      _not_a_note ->
        {:ok, entries}
    end
  end

  @doc """
  Puts each note among `ids` on its part's `staff`, at its own pitch, in
  turn (rests among them, and notes whose part has no such staff among
  `staves`, are left alone).
  """
  @spec restaff_all([Entry.t()], [Ecto.UUID.t()], Note.staff(), [Staves.t()]) ::
          {:ok, [Entry.t()]} | error()
  def restaff_all(entries, ids, staff, staves) do
    each_moved(entries, ids, staves, fn _entries, _id -> staff end)
  end

  @doc """
  Moves each note among `ids` that has left its staff's half of the gap
  (`staff_for/2`) to its part's other staff, in turn, so the notes of a
  chord moved together stay together. A note whose part has one staff
  (among `staves`) stays where it is.
  """
  @spec settle([Entry.t()], [Ecto.UUID.t()], [Staves.t()]) :: {:ok, [Entry.t()]} | error()
  def settle(entries, ids, staves), do: each_moved(entries, ids, staves, &crossing/2)

  @doc """
  The staff of a grand staff that a note on `staff` at `step` belongs on
  (whether its part has that staff is `restaff/4`'s question).
  """
  @spec staff_for(Note.staff(), integer()) :: Note.staff()
  def staff_for(:bass, step) when step > @bass_highest, do: :treble
  def staff_for(:treble, step) when step < @treble_lowest, do: :bass
  def staff_for(staff, _step), do: staff

  defp continue_if_ok({:ok, _entries} = ok), do: {:cont, ok}
  defp continue_if_ok(error), do: {:halt, error}

  # Where the note `id` should go, or nil when it stays.
  defp crossing(entries, id) do
    case Enum.find(entries, &(&1.event.id == id)) do
      %Entry{kind: :note, event: %{staff: staff, step: step}} -> other_staff(staff, step)
      _rest_or_missing -> nil
    end
  end

  # Moves each of `ids` to the staff `staff_of.(entries, id)` gives (nil:
  # it stays), one after another.
  defp each_moved(entries, ids, staves, staff_of) do
    Enum.reduce_while(ids, {:ok, entries}, fn id, {:ok, entries} ->
      case staff_of.(entries, id) do
        nil -> {:cont, {:ok, entries}}
        staff -> entries |> restaff(id, staff, staves) |> continue_if_ok()
      end
    end)
  end

  # The lowest voice no note on the staff overlaps.
  defp free_voice(moving, on_staff) do
    taken =
      for %Entry{kind: :note} = note <- on_staff, overlap?(note, moving), do: note.event.voice

    case Enum.find(Note.voices(), &(&1 not in taken)) do
      nil -> {:error, :overlap}
      voice -> {:ok, voice}
    end
  end

  # The voice of the chord it joins, unless the chord already has its pitch.
  defp join(moving, [first | _] = chord) do
    case Enum.any?(chord, &(&1.event.step == moving.event.step)) do
      true -> {:error, :duplicate}
      false -> {:ok, first.event.voice}
    end
  end

  defp other_staff(staff, step) do
    case staff_for(staff, step) do
      ^staff -> nil
      other -> other
    end
  end

  defp overlap?(a, b), do: a.start < b.start + b.ticks and b.start < a.start + a.ticks

  defp place_on(moving, others, staff) do
    target = {moving.event.part_id, staff}
    on_staff = Enum.filter(others, &(Staves.of_event(&1.event) == target))

    with {:ok, voice} <- voice_for(moving, on_staff) do
      # A tie can't reach across staves; one into it goes when the score is
      # rebuilt.
      moved = %{moving | event: %{moving.event | staff: staff, voice: voice, tie_to: nil}}
      {:ok, [moved | Enum.reject(others, &rest_under?(&1, moved))]}
    end
  end

  defp rest_under?(%Entry{kind: :rest} = rest, moved) do
    Staves.of_event(rest.event) == Staves.of_event(moved.event) and
      rest.event.voice == moved.event.voice and
      overlap?(rest, moved)
  end

  defp rest_under?(_entry, _moved), do: false

  defp same_time?(%Entry{kind: :note, start: start, ticks: ticks}, %Entry{
         start: start,
         ticks: ticks
       }) do
    true
  end

  defp same_time?(_entry, _moving), do: false

  # A note starting and ending with it joins that chord; otherwise a voice
  # with room.
  defp voice_for(moving, on_staff) do
    case Enum.filter(on_staff, &same_time?(&1, moving)) do
      [] -> free_voice(moving, on_staff)
      chord -> join(moving, chord)
    end
  end

  # Moves the note to its part's `staff`, if its part has one; else
  # `entries` stay as they are.
  defp within_part(entries, {moving, others}, staff, staves) do
    case {moving.event.part_id, staff} in staves do
      true -> place_on(moving, others, staff)
      false -> {:ok, entries}
    end
  end
end
