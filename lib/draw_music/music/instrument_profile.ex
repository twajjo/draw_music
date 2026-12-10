defmodule DrawMusic.Music.InstrumentProfile do
  @moduledoc """
  What a part on one General MIDI instrument starts with and may play
  (`DrawMusic.Music.Instruments`): its range as it sounds (concert pitch),
  as MIDI note numbers, and the staff layout and short name a new part on
  it gets (no short name means the part's name is used on every line).
  """

  @enforce_keys [:program, :lowest_midi, :highest_midi, :layout, :short_name]
  defstruct [:program, :lowest_midi, :highest_midi, :layout, :short_name]

  @type t :: %__MODULE__{
          program: 0..127,
          lowest_midi: 21..108,
          highest_midi: 21..108,
          layout: DrawMusic.Music.Part.layout(),
          short_name: String.t() | nil
        }
end
