defmodule DrawMusicWeb.Editor.PaletteState do
  @moduledoc """
  The palette's state, kept by `DrawMusicWeb.EditorLive` and shown by
  `DrawMusicWeb.Editor.Palette`: the armed item (nil when nothing is),
  which row the palette shows (notes or rests), whether placing inserts
  (the default) or overlays, how long notes played on a MIDI keyboard
  are (the user's preference to start with), and which part they go into
  (`midi_part_id`; nil for the default, see
  `DrawMusicWeb.EditorSupport.KeyEntry.entry_part/2`). Recording in time
  (`plans/midi-recording-design.md`): whether a take is being recorded,
  and this session's click, count-in (bars) and grid. Changed by the
  palette's, the MIDI capture menu's and the recorder's
  `{:palette, changes}` intents.
  """

  alias DrawMusicWeb.EditorSupport.Armed

  alias DrawMusic.Music.Recording

  @fields [
    :armed,
    :row_kind,
    :insert?,
    :midi_length,
    :midi_part_id,
    :recording?,
    :record_click?,
    :record_count_in,
    :record_grid
  ]

  defstruct armed: nil,
            row_kind: :note,
            insert?: true,
            midi_length: :picked,
            midi_part_id: nil,
            recording?: false,
            record_click?: true,
            record_count_in: 1,
            record_grid: :sixteenth

  @type t :: %__MODULE__{
          armed: Armed.t() | nil,
          row_kind: :note | :rest,
          insert?: boolean(),
          midi_length: :picked | :held,
          midi_part_id: Ecto.UUID.t() | nil,
          recording?: boolean(),
          record_click?: boolean(),
          record_count_in: 0..2,
          record_grid: Recording.grid()
        }

  @doc "`palette` with the `changes` a `{:palette, changes}` intent names."
  @spec change(t(), map()) :: t()
  def change(%__MODULE__{} = palette, changes) do
    struct(palette, Map.take(changes, @fields))
  end
end
