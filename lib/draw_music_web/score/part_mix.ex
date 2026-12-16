defmodule DrawMusicWeb.Score.PartMix do
  @moduledoc """
  How one part is heard in Play while the editor is open
  (`DrawMusicWeb.Score.Mix`): muted, soloed, and how loud. For listening
  only; never saved.
  """

  defstruct muted?: false, solo?: false, volume_percent: 100

  @type t :: %__MODULE__{
          muted?: boolean(),
          solo?: boolean(),
          volume_percent: 0..100
        }
end
