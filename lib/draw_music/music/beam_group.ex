defmodule DrawMusic.Music.BeamGroup do
  @moduledoc """
  Notes beamed together in one measure (see `DrawMusic.Music.Beaming`):
  the offsets of the notes or chords, in one voice of one staff of a part.
  """

  @enforce_keys [:part_id, :staff, :voice, :offsets]
  defstruct [:part_id, :staff, :voice, :offsets]

  @type t :: %__MODULE__{
          part_id: Ecto.UUID.t() | nil,
          staff: DrawMusic.Music.Note.staff(),
          voice: pos_integer(),
          offsets: [non_neg_integer()]
        }
end
