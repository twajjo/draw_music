defmodule DrawMusicWeb.Score.PartSounds do
  @moduledoc """
  Which instrument each part plays on, for the browser's audio engine (the
  transport's `data-instruments`): each part's own, or, while the user
  hears all parts as one instrument, that one for every part. `default`
  plays a sound whose part isn't in the table (notes from before parts):
  the first part's instrument, the piano with no parts.
  """

  alias DrawMusic.Music.{Part, Score}
  alias DrawMusicWeb.Score.InstrumentSource

  @derive Jason.Encoder
  @enforce_keys [:parts, :default]
  defstruct [:parts, :default]

  @type t :: %__MODULE__{
          parts: %{Ecto.UUID.t() => InstrumentSource.t()},
          default: InstrumentSource.t()
        }

  @doc """
  The table for `score`'s parts; with `hear_as` a GM program, every part
  plays on it instead of its own.
  """
  @spec for_score(Score.t(), 0..127 | nil) :: t()
  def for_score(%Score{parts: parts} = score, hear_as) do
    source = fn program ->
      InstrumentSource.for_program(hear_as || program)
    end

    %__MODULE__{
      parts: Map.new(parts, fn %Part{} = part -> {part.id, source.(part.instrument)} end),
      default: source.(Score.instrument(score))
    }
  end
end
