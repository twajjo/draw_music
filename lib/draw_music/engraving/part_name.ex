defmodule DrawMusic.Engraving.PartName do
  @moduledoc """
  A part's name at the left of a system (see
  `DrawMusic.Engraving.SystemStart`): `text` ends at `x` and is centred
  on `y`, the middle of the part's staves.
  """

  # Text size and a rough width per character, in staff spaces.
  @font_size 1.8
  @char_width 0.95

  @enforce_keys [:text, :x, :y]
  defstruct [:text, :x, :y]

  @type t :: %__MODULE__{text: String.t(), x: number(), y: number()}

  @doc "The size the names are drawn at, in staff spaces."
  @spec font_size() :: number()
  def font_size, do: @font_size

  @doc "Roughly how wide `text` is drawn, in staff spaces."
  @spec width(String.t()) :: number()
  def width(text), do: String.length(text) * @char_width
end
