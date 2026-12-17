defmodule DrawMusicWeb.Score.PartSounds do
  @moduledoc """
  How each part sounds, for the browser's audio engine (the transport's
  `data-instruments`): on its own instrument or the one the Mixer hears it
  as, and, in Play, at the Mixer's volume, or not at all
  (`DrawMusicWeb.Score.Mix`). `default` plays a sound whose part isn't in
  the table (notes from before parts): as the first part sounds, the piano
  with no parts.
  """

  alias DrawMusic.Music.{Part, Score}
  alias DrawMusicWeb.Score.{InstrumentSource, Mix, PartSound}

  @derive Jason.Encoder
  @enforce_keys [:parts, :default]
  defstruct [:parts, :default]

  @type t :: %__MODULE__{
          parts: %{Ecto.UUID.t() => PartSound.t()},
          default: InstrumentSource.t()
        }

  @doc "The table for `score`'s parts, mixed and heard as `mix` says."
  @spec for_score(Score.t(), Mix.t()) :: t()
  def for_score(%Score{parts: parts} = score, %Mix{} = mix) do
    # Settings of parts no longer there (a solo among them) count for nothing.
    mix = Mix.for_parts(mix, parts)

    %__MODULE__{
      parts:
        Map.new(parts, fn %Part{} = part ->
          {part.id,
           %PartSound{
             source: InstrumentSource.for_program(program(mix, part)),
             volume_percent: Mix.part(mix, part.id).volume_percent,
             audible?: Mix.audible?(mix, part.id)
           }}
        end),
      default: InstrumentSource.for_program(default_program(score, mix))
    }
  end

  @doc """
  The GM program each part, and the default, plays on: what a new Hear as
  changes (and samples installed meanwhile don't).
  """
  @spec programs(t()) :: %{(Ecto.UUID.t() | :default) => 0..127}
  def programs(%__MODULE__{parts: parts, default: default}) do
    parts
    |> Map.new(fn {id, %PartSound{source: source}} -> {id, source.program} end)
    |> Map.put(:default, default.program)
  end

  defp default_program(%Score{parts: [first | _others]}, mix), do: program(mix, first)
  defp default_program(score, _mix), do: Score.instrument(score)

  defp program(mix, %Part{} = part), do: Mix.part(mix, part.id).hear_as || part.instrument
end
