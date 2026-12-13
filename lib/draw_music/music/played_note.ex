defmodule DrawMusic.Music.PlayedNote do
  @moduledoc """
  One key played in a recording: its MIDI number, and when it went down
  and came up, in milliseconds from where the take starts (negative in the
  count-in).
  """

  @enforce_keys [:midi, :on_ms, :off_ms]
  defstruct [:midi, :on_ms, :off_ms]

  @type t :: %__MODULE__{midi: 0..127, on_ms: integer(), off_ms: integer()}
end
