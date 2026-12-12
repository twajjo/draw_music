defmodule DrawMusic.Music.Click do
  @moduledoc """
  One metronome click: when it sounds, in milliseconds from where a take
  starts (negative in the count-in), and whether it marks a bar's first
  beat.
  """

  @enforce_keys [:at_ms, :accent?]
  defstruct [:at_ms, :accent?]

  @type t :: %__MODULE__{at_ms: float(), accent?: boolean()}
end
