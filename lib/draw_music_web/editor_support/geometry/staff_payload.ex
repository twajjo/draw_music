defmodule DrawMusicWeb.EditorSupport.Geometry.StaffPayload do
  @moduledoc """
  One staff of the score as the browser hook needs it: its `key`
  (`DrawMusic.Music.Staves.key/1`, how notes, columns and events name it),
  its part's id (staves of one part are where a dragged note may cross),
  the y of its top line in its system, and the step on that line.
  """

  @derive Jason.Encoder
  @enforce_keys [:key, :part, :top, :top_step]
  defstruct [:key, :part, :top, :top_step]

  @type t :: %__MODULE__{
          key: String.t(),
          part: Ecto.UUID.t() | nil,
          top: number(),
          top_step: integer()
        }
end
