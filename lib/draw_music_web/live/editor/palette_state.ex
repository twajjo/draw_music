defmodule DrawMusicWeb.Editor.PaletteState do
  @moduledoc """
  The palette's state, kept by `DrawMusicWeb.EditorLive` and shown by
  `DrawMusicWeb.Editor.Palette`: the armed item (nil when nothing is),
  which row the palette shows (notes or rests), whether placing inserts
  (the default) or overlays, and how long notes played on a MIDI keyboard
  are (the user's preference to start with). Changed by the palette's
  `{:palette, changes}` intents.
  """

  alias DrawMusicWeb.EditorSupport.Armed

  defstruct armed: nil, row_kind: :note, insert?: true, midi_length: :picked

  @type t :: %__MODULE__{
          armed: Armed.t() | nil,
          row_kind: :note | :rest,
          insert?: boolean(),
          midi_length: :picked | :held
        }

  @doc "`palette` with the `changes` a `{:palette, changes}` intent names."
  @spec change(t(), map()) :: t()
  def change(%__MODULE__{} = palette, changes) do
    struct(palette, Map.take(changes, [:armed, :row_kind, :insert?, :midi_length]))
  end
end
