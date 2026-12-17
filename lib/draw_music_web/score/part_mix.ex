defmodule DrawMusicWeb.Score.PartMix do
  @moduledoc """
  How one part is heard while the editor is open (`DrawMusicWeb.Score.Mix`):
  muted, soloed and how loud in Play, and the instrument it is heard as
  (`hear_as`, a GM program; nil: its own). For listening only; never saved.
  """

  defstruct muted?: false, solo?: false, volume_percent: 100, hear_as: nil

  @type t :: %__MODULE__{
          muted?: boolean(),
          solo?: boolean(),
          volume_percent: 0..100,
          hear_as: 0..127 | nil
        }
end
