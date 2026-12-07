defmodule DrawMusic.Engraving.Column do
  @moduledoc """
  One moment of a measure where something starts on any staff: its
  `offset` (ticks into the measure), the `x` its noteheads and rests are
  drawn at, and the `staves` (`DrawMusic.Music.Staves`) that have
  something starting there. Columns are shared by all the staves, so they
  stay aligned; each has an insertion gap to its left (see
  `DrawMusic.Engraving.MeasureGeometry`). The browser is sent each staff
  by its kind (`DrawMusicWeb.EditorSupport.Geometry`).
  """

  @derive Jason.Encoder
  @enforce_keys [:offset, :x, :staves]
  defstruct [:offset, :x, :staves]

  @type t :: %__MODULE__{
          offset: non_neg_integer(),
          x: float(),
          staves: [DrawMusic.Music.Staves.t()] | [DrawMusic.Music.Part.staff_kind()]
        }
end
