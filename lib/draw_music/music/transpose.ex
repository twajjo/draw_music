defmodule DrawMusic.Music.Transpose do
  @moduledoc """
  Moves a whole score from one key to another, tonic to tonic. Letters move
  by the distance between the tonics and pitches by the matching number of
  semitones, so notes in the old key land in the new key and chromatic
  notes keep their relationship to it.
  """

  alias DrawMusic.Music.{Pitch, Ranges, Score}

  @steps_per_octave Pitch.steps_per_octave()
  @semitones_per_octave Pitch.semitones_per_octave()
  @tritone div(@semitones_per_octave, 2)

  @typedoc "A key as its key signature (-7..7) and mode."
  @type key :: {-7..7, :major | :minor}

  @doc """
  Transposes `score` from key `{sf, mode}` to key `{sf, mode}`. `direction`
  is `:nearest` (the smaller move, up on a tritone), `:up` or `:down`.
  Returns `{:error, :out_of_range}` if a note would leave its part's range
  (`DrawMusic.Music.Ranges`).
  """
  @spec to_key(Score.t(), key(), key()) :: {:ok, Score.t()} | {:error, :out_of_range}
  @spec to_key(Score.t(), key(), key(), :nearest | :up | :down) ::
          {:ok, Score.t()} | {:error, :out_of_range}
  def to_key(%Score{} = score, {from_sf, from_mode}, {to_sf, to_mode}, direction \\ :nearest) do
    {from_letter, from_pc} = Pitch.tonic(from_sf, from_mode)
    {to_letter, to_pc} = Pitch.tonic(to_sf, to_mode)

    {steps, semis} =
      interval(
        Integer.mod(to_letter - from_letter, @steps_per_octave),
        Integer.mod(to_pc - from_pc, @semitones_per_octave),
        direction
      )

    measures =
      Enum.map(score.measures, fn m ->
        %{m | notes: Enum.map(m.notes, &move(&1, steps, semis, to_sf))}
      end)

    # A note already out of its range (an imported file's, say) may stay so.
    already = MapSet.new(Ranges.outside(score), fn {_index, note} -> note.id end)
    moved = %{score | measures: measures}
    unplayable = for {_index, note} <- Ranges.outside(moved), note.id not in already, do: note

    case unplayable do
      [] -> {:ok, moved}
      _out_of_range -> {:error, :out_of_range}
    end
  end

  defp interval(steps_up, semis_up, :up), do: {steps_up, semis_up}
  defp interval(0, 0, :down), do: {0, 0}

  defp interval(steps_up, semis_up, :down) do
    {steps_up - @steps_per_octave, semis_up - @semitones_per_octave}
  end

  defp interval(steps_up, semis_up, :nearest) when semis_up <= @tritone do
    interval(steps_up, semis_up, :up)
  end

  defp interval(steps_up, semis_up, :nearest), do: interval(steps_up, semis_up, :down)

  defp move(note, steps, semis, to_sf) do
    {step, alter} = Pitch.transpose(note.step, note.alter, steps, semis, to_sf)
    %{note | step: step, alter: alter}
  end
end
