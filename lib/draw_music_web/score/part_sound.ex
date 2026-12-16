defmodule DrawMusicWeb.Score.PartSound do
  @moduledoc """
  How one part sounds, for the browser's audio engine (an entry of
  `DrawMusicWeb.Score.PartSounds`): its instrument's source, and, in Play,
  its volume and whether it sounds at all (`DrawMusicWeb.Score.Mix`).
  """

  alias DrawMusicWeb.Score.InstrumentSource

  @enforce_keys [:source, :volume_percent, :audible?]
  defstruct [:source, :volume_percent, :audible?]

  @type t :: %__MODULE__{
          source: InstrumentSource.t(),
          volume_percent: 0..100,
          audible?: boolean()
        }

  defimpl Jason.Encoder do
    def encode(%{source: source, volume_percent: volume_percent, audible?: audible?}, opts) do
      Jason.Encode.map(%{source: source, volume_percent: volume_percent, audible: audible?}, opts)
    end
  end
end
