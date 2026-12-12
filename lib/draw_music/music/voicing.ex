defmodule DrawMusic.Music.Voicing do
  @moduledoc """
  Played notes (a key, a start and a length, in ticks) into one staff's
  entries, as MIDI import and recording both need:

    * an overlap shorter than a sixteenth is legato playing and is trimmed;
    * notes struck together with the same length form a chord;
    * a chord goes in the lowest of the four voices that is free when it
      starts, higher chords first at a shared onset, so a held note under
      moving ones keeps its length;
    * a chord that finds all four voices busy is dropped.
  """

  alias DrawMusic.Music.{Duration, Entry, Note, Part, Pitch}

  # Overlaps shorter than a sixteenth are legato, not a second voice.
  @legato Duration.ticks(:sixteenth)

  @doc """
  The entries for `notes` (`{midi, start, ticks}`) on `staff`, spelled in
  the key of `sf`, each note in the part with `part_id`.
  """
  @spec entries(
          [{0..127, non_neg_integer(), pos_integer()}],
          Part.staff_kind(),
          integer(),
          Ecto.UUID.t() | nil
        ) :: [Entry.t()]
  def entries(notes, staff, sf, part_id) do
    onsets =
      notes
      |> Enum.map(&elem(&1, 1))
      |> Enum.uniq()
      |> Enum.sort()

    next_onset = Map.new(Enum.zip(onsets, tl(onsets ++ [nil])))

    notes
    |> Enum.map(fn {key, start, ticks} ->
      {key, start, trim_legato(start, ticks, next_onset[start])}
    end)
    |> Enum.group_by(fn {_key, start, ticks} -> {start, ticks} end, &elem(&1, 0))
    |> Enum.sort_by(fn {{start, _ticks}, keys} -> {start, -Enum.max(keys)} end)
    |> Enum.flat_map_reduce(Map.new(Note.voices(), &{&1, 0}), fn {{start, ticks}, keys}, free ->
      case Enum.find(Note.voices(), &(free[&1] <= start)) do
        nil ->
          {[], free}

        voice ->
          {chord(keys, {part_id, staff, voice}, start, ticks, sf),
           Map.put(free, voice, start + ticks)}
      end
    end)
    |> elem(0)
  end

  # Repeated letters in a chord keep the first.
  defp chord(keys, {part_id, staff, voice}, start, ticks, sf) do
    spellings =
      keys
      |> Enum.map(&Pitch.spell(&1, sf))
      |> Enum.uniq_by(&elem(&1, 0))

    for {step, alter} <- spellings do
      note = %Note{
        id: Ecto.UUID.generate(),
        part_id: part_id,
        staff: staff,
        voice: voice,
        offset: 0,
        value: nil,
        dots: 0,
        step: step,
        alter: alter
      }

      %Entry{kind: :note, start: start, ticks: ticks, event: note}
    end
  end

  defp trim_legato(start, ticks, next)
       when is_integer(next) and start + ticks > next and start + ticks - next < @legato do
    next - start
  end

  defp trim_legato(_start, ticks, _next), do: ticks
end
