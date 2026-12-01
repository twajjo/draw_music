defmodule DrawMusic.Engraving.StaffPlace do
  @moduledoc """
  Where one staff sits in a system: the staff (`{part_id, kind}`, see
  `DrawMusic.Music.Staves`) and the y of its top line, in staff spaces down
  from the system's first staff (`DrawMusic.Engraving.StaffStack`).
  `DrawMusic.Engraving.Staff` places steps on it.
  """

  @enforce_keys [:staff, :top]
  defstruct [:staff, :top]

  @type t :: %__MODULE__{staff: DrawMusic.Music.Staves.t(), top: number()}
end
