defmodule DrawMusic.Music.Score do
  @moduledoc """
  The music of a version: its parts (the instrument lines, in score order),
  its measures, in order, and the tempo changes inside it (ordered by
  tick). Key, time signature, pickup and the starting tempo live on the
  version (see `DrawMusic.Music.Context`).

  A score saved before parts has none; `with_parts/2` gives it its one
  grand part (see `plans/parts-arrangements.md`).
  """

  use Ecto.Schema
  import Ecto.Changeset

  alias DrawMusic.Music.{Measure, Part, TempoChange}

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

  @doc "A score of `count` empty measures (no parts: see `with_parts/2`)."
  @spec new() :: t()
  @spec new(pos_integer()) :: t()
  def new(count \\ 1) when count >= 1 do
    %__MODULE__{measures: for(_ <- 1..count, do: Measure.new())}
  end

  @doc """
  The score with parts: one without any gets one grand part on
  `instrument`; one that has parts is left as it is.
  """
  @spec with_parts(t(), 0..127) :: t()
  def with_parts(%__MODULE__{parts: []} = score, instrument) do
    %{score | parts: [Part.grand(instrument)]}
  end

  def with_parts(%__MODULE__{} = score, _instrument), do: score
end
