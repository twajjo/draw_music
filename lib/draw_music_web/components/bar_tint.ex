defmodule DrawMusicWeb.BarTint do
  @moduledoc """
  A bar's box over the score, in percent of the score's box (so it follows
  both layouts), for shading it: the locked bars
  (`DrawMusicWeb.Editor.MeasureLocks`).
  """

  @enforce_keys [:index, :left, :width, :top, :height]
  defstruct [:index, :left, :width, :top, :height]

  @type t :: %__MODULE__{
          index: non_neg_integer(),
          left: float(),
          width: float(),
          top: float(),
          height: float()
        }
end
