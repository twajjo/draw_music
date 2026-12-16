defmodule DrawMusicWeb.Score.PartSounds do
  @moduledoc """
  How each part sounds, for the browser's audio engine (the transport's
  `data-instruments`): on its own instrument, or, while the user hears all
  parts as one instrument, that one for every part; and, in Play, at the
  Mixer's volume, or not at all (`DrawMusicWeb.Score.Mix`). `default`
  plays a sound whose part isn't in the table (notes from before parts):
  the first part's instrument, the piano with no parts.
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

  @doc """
  The table for `score`'s parts, mixed as `mix` says; with `hear_as` a GM
  program, every part plays on it instead of its own.
  """
  @spec for_score(Score.t(), 0..127 | nil, Mix.t()) :: t()
  def for_score(%Score{parts: parts} = score, hear_as, %Mix{} = mix) do
    # Settings of parts no longer there (a solo among them) count for nothing.
    mix = Mix.for_parts(mix, parts)

    source = fn program ->
      InstrumentSource.for_program(hear_as || program)
    end

    %__MODULE__{
      parts:
        Map.new(parts, fn %Part{} = part ->
          {part.id,
           %PartSound{
             source: source.(part.instrument),
             volume_percent: Mix.part(mix, part.id).volume_percent,
             audible?: Mix.audible?(mix, part.id)
           }}
        end),
      default: source.(Score.instrument(score))
    }
  end
end
