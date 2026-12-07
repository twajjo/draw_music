defmodule DrawMusicWeb.EditorSupport.Geometry.Payload do
  @moduledoc """
  The score geometry the `.ScoreCanvas` browser hook maps the pointer with
  (sent as JSON in `data-geometry`): each system's place and measures, the
  score's staves top to bottom (where each sits in a system), the key, and
  the width of a bar rest (to hit-test it where it's drawn, centred in its
  bar). Units are staff spaces.
  """

  alias DrawMusicWeb.EditorSupport.Geometry.{StaffPayload, SystemPayload}

  @derive Jason.Encoder
  @enforce_keys [:systems, :staves, :padding, :sf, :ppq, :bar_rest_width]
  defstruct [:systems, :staves, :padding, :sf, :ppq, :bar_rest_width]

  @type t :: %__MODULE__{
          systems: [SystemPayload.t()],
          staves: [StaffPayload.t()],
          padding: number(),
          sf: -7..7,
          ppq: pos_integer(),
          bar_rest_width: float()
        }
end
