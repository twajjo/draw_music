defmodule DrawMusic.Music.Ranges do
  @moduledoc """
  Whether notes are within their part's range: what its instrument can play
  as it sounds (`DrawMusic.Music.Instruments`), and always within the
  piano's A0–C8. A note whose part isn't among the parts (none should be)
  is held to the first part's range; with no parts at all, to the piano's.
  """

  alias DrawMusic.Music.{InstrumentProfile, Instruments, Note, Part, Pitch, Score}

  @doc "Whether `note` is within its part's range, among `parts`."
  @spec fits?([Part.t()], Note.t()) :: boolean()
  def fits?(parts, %Note{step: step, alter: alter} = note) do
    Pitch.playable?(step, alter) and within_instrument?(part_of(parts, note), note)
  end

  @doc "Whether MIDI key `midi` is within `part`'s range (and the piano's)."
  @spec midi_fits?(Part.t(), integer()) :: boolean()
  def midi_fits?(%Part{instrument: instrument}, midi) do
    %InstrumentProfile{lowest_midi: lowest, highest_midi: highest} =
      Instruments.profile(instrument)

    Pitch.in_range?(midi) and midi in lowest..highest
  end

  @doc "The score's notes outside their part's range, each with its bar's index."
  @spec outside(Score.t()) :: [{non_neg_integer(), Note.t()}]
  def outside(%Score{parts: parts, measures: measures}) do
    for {measure, index} <- Enum.with_index(measures),
        note <- measure.notes,
        not fits?(parts, note),
        do: {index, note}
  end

  defp part_of([], _note), do: nil

  defp part_of([first | _others] = parts, %Note{part_id: part_id}) do
    Enum.find(parts, first, &(&1.id == part_id))
  end

  defp within_instrument?(nil = _part, _note), do: true

  defp within_instrument?(%Part{} = part, %Note{step: step, alter: alter}) do
    midi_fits?(part, Pitch.midi(step, alter))
  end
end
