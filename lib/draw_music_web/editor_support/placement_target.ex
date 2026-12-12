defmodule DrawMusicWeb.EditorSupport.PlacementTarget do
  @moduledoc """
  Where the user clicked to place, as validated from the browser's `place`
  event (see `DrawMusicWeb.EditorSupport.Placing.parse/1`): measure, offset into
  it, the part and its staff, step, and the alteration of a held modifier
  (nil if none). A nil `part_id` is the score's first part. MIDI entry
  names the part chosen in the MIDI capture menu.
  """

  @enforce_keys [:measure, :offset, :staff, :step]
  defstruct [:measure, :offset, :part_id, :staff, :step, :alter]

  @type t :: %__MODULE__{
          measure: non_neg_integer(),
          offset: non_neg_integer(),
          part_id: Ecto.UUID.t() | nil,
          staff: DrawMusic.Music.Part.staff_kind(),
          step: integer(),
          alter: -2..2 | nil
        }
end
