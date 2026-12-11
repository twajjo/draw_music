defmodule DrawMusic.Music.Score do
  @moduledoc """
  The music of a version: its parts (the instrument lines, in score order),
  its measures, in order, and the tempo changes inside it (ordered by
  tick). Key, time signature, pickup and the starting tempo live on the
  version (see `DrawMusic.Music.Context`).

  A score saved before parts has none; `with_parts/2` gives it its one
  grand part, and puts its notes and rests in it (see
  `plans/parts-arrangements.md`).
  """

  use Ecto.Schema
  import Ecto.Changeset

  alias DrawMusic.Music.{Measure, Part, TempoChange}

  @piano 0

  @primary_key false
  embedded_schema do
    embeds_many :parts, Part, on_replace: :delete
    embeds_many :measures, Measure, on_replace: :delete
    embeds_many :tempos, TempoChange, on_replace: :delete
  end

  @type t :: %__MODULE__{parts: [Part.t()], measures: [Measure.t()], tempos: [TempoChange.t()]}

  @spec changeset(t(), map()) :: Ecto.Changeset.t()
  def changeset(score, attrs) do
    score
    |> cast(attrs, [])
    |> cast_embed(:parts)
    |> cast_embed(:measures)
    |> cast_embed(:tempos)
  end

  @doc """
  The instrument the score is played on: its first part's (a score
  without parts yet is the piano's). Each part plays its own from PR 12.
  """
  @spec instrument(t()) :: 0..127
  def instrument(%__MODULE__{parts: [%Part{instrument: instrument} | _others]}), do: instrument
  def instrument(%__MODULE__{parts: []}), do: @piano

  @doc "A score of `count` empty measures (no parts: see `with_parts/2`)."
  @spec new() :: t()
  @spec new(pos_integer()) :: t()
  def new(count \\ 1) when count >= 1 do
    %__MODULE__{measures: for(_ <- 1..count, do: Measure.new())}
  end

  @doc """
  The score with parts, and every note and rest in one: a score without
  parts gets one grand part on `instrument`, and a note or rest without a
  part (saved before parts) goes in the first part.
  """
  @spec with_parts(t(), 0..127) :: t()
  def with_parts(%__MODULE__{parts: []} = score, instrument) do
    with_parts(%{score | parts: [Part.grand(instrument)]}, instrument)
  end

  def with_parts(%__MODULE__{parts: [%Part{id: first} | _others]} = score, _instrument) do
    measures =
      Enum.map(score.measures, fn measure ->
        %{
          measure
          | notes: Enum.map(measure.notes, &in_part(&1, first)),
            rests: Enum.map(measure.rests, &in_part(&1, first))
        }
      end)

    %{score | measures: measures}
  end

  defp in_part(%{part_id: nil} = event, part_id), do: %{event | part_id: part_id}
  defp in_part(event, _part_id), do: event
end
