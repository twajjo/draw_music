defmodule DrawMusicWeb.Editor.Palette do
  @moduledoc """
  The editor's toolbar as a standalone LiveComponent: a thin strip of
  what is in both modes (the Edit/Play switch and the `:below_mode` slot,
  Page and Strip, on the left; the `:below_trailing` slot, MIDI capture
  and Sheet, and help in the middle; the `:trailing` slot, save, on the
  right, free to grow without moving a button) over the current
  mode's two full-width rows of tools (`DrawMusicWeb.Palette.EditTools`,
  or the `:play_controls` slot). Nothing moves with the window's width or
  the mode. It handles its buttons and its keyboard shortcuts (the colocated
  `.PaletteKeys` hook) and reports the results.

  The palette's state (what is armed, notes or rests, Insert or Overlay)
  is the editor's, because the score uses it too; the palette receives it,
  works out the next state with `DrawMusicWeb.EditorSupport.Arming`, and reports
  it. Playback isn't the palette's: the `:play_controls` slot is rendered
  in both modes, so what fills it (`DrawMusicWeb.Editor.Transport`) stays
  mounted and shows its controls in Play mode only.

  ## Inputs
    * `:id`: the component's id (required by LiveView).
    * `:armed`, `:row_kind`, `:insert?`: the palette's state.
    * `:beat`: the value that is one beat in the score's meter, as
      `{value, dots}` (`DrawMusicWeb.EditorSupport.Arming.beat/1`): the durations
      mark it, and B arms it.
    * `:selection`: the selected ids, which the dot, the accidentals and
      the chords change when nothing is armed.
    * `:can_undo?`, `:can_redo?`, `:mode` (the key's), `:editor_mode`.
    * `:key_suggestion`: better keys for the score
      (`DrawMusic.Music.KeySuggestion`), for the Suggest key button.
    * The `:below_mode`, `:play_controls`, `:trailing` and
      `:below_trailing` slots, placed in the toolbar.

  ## Intents
    * `{:palette, changes}`: the palette's new state, what changed of
      `armed`, `row_kind` and `insert?`.
    * `{:edit, fun}`: the dot or an accidental on the selection.
    * `{:edit, fun, :select}`: a chord built on the selected notes.
    * `{:session, fun}`: select all.
    * `{:mode, mode}`: the Edit/Play buttons and P.
    * `{:history, :undo | :redo}`: the buttons and their keys.
    * `{:open, :settings}`: the settings button.
    * `{:open, :parts}`: the parts button.
    * `{:rekey, {sf, mode}}`: a key chosen from Suggest key, one it offered.
  """

  use DrawMusicWeb, :live_component

  import DrawMusicWeb.PaletteComponents
  import DrawMusicWeb.Palette.EditTools

  alias DrawMusic.Music.{KeyFit, KeySuggestion, Session, TempoEditing, Timeline}
  alias DrawMusicWeb.Editor.Intent
  alias DrawMusicWeb.EditorSupport.Arming
  alias DrawMusicWeb.EditorSupport.Commands

  # What an input left out defaults to.
  @defaults %{
    armed: nil,
    row_kind: :note,
    insert?: false,
    beat: {:quarter, 0},
    selection: [],
    can_undo?: false,
    can_redo?: false,
    mode: :major,
    editor_mode: :edit,
    key_suggestion: %KeySuggestion{accidentals: 0, keys: [], worth_it?: false},
    below_mode: [],
    play_controls: [],
    trailing: [],
    below_trailing: []
  }

  # Edit mode's events; in Play mode (its buttons gone, its keys off) a
  # stray one is ignored.
  @edit_events ~w(arm arm_beat arm_value arm_chord arm_tie disarm single_notes toggle_rest toggle_dot
                  set_accidental toggle_insert select_all undo redo open_parts open_settings rekey)

  @impl true
  @spec handle_event(String.t(), map(), Phoenix.LiveView.Socket.t()) ::
          {:noreply, Phoenix.LiveView.Socket.t()}
  def handle_event(event, _params, %{assigns: %{editor_mode: :play}} = socket)
      when event in @edit_events do
    {:noreply, socket}
  end

  def handle_event("arm", %{"kind" => kind, "value" => value}, socket) do
    report_armed(Arming.arm(socket.assigns.armed, kind, value))
    {:noreply, socket}
  end

  # B arms one beat of the meter, of the row's kind.
  def handle_event("arm_beat", _params, socket) do
    %{armed: armed, row_kind: row_kind, beat: beat} = socket.assigns
    Intent.notify({:palette, %{armed: Arming.arm_beat(armed, row_kind, beat)}})
    {:noreply, socket}
  end

  # The number keys arm a length of the row's kind, note or rest.
  def handle_event("arm_value", %{"value" => value}, socket) do
    %{armed: armed, row_kind: row_kind} = socket.assigns
    report_armed(Arming.arm(armed, Atom.to_string(row_kind), value))
    {:noreply, socket}
  end

  # Chords don't apply to rests. With nothing armed and notes selected, a
  # chord turns the selected notes into that chord; otherwise it turns chord
  # mode on (or, picked again, off), whichever of length and chord came first.
  def handle_event("arm_chord", _params, %{assigns: %{row_kind: :rest}} = socket) do
    {:noreply, socket}
  end

  def handle_event("arm_chord", params, socket) do
    %{armed: armed, selection: selection} = socket.assigns

    case {Arming.chord(params), armed, selection} do
      {:error, _armed, _selection} ->
        :ok

      {{:ok, chord}, nil, [_ | _] = ids} ->
        Intent.notify({:edit, Commands.chordify(ids, chord), :select})

      {{:ok, chord}, armed, _selection} ->
        Intent.notify({:palette, %{armed: Arming.arm_chord(armed, chord)}})
    end

    {:noreply, socket}
  end

  def handle_event("arm_tie", _params, socket) do
    Intent.notify({:palette, %{armed: Arming.arm_tie()}})
    {:noreply, socket}
  end

  def handle_event("disarm", _params, socket) do
    Intent.notify({:palette, %{armed: nil}})
    {:noreply, socket}
  end

  def handle_event("open_parts", _params, socket) do
    Intent.notify({:open, :parts})
    {:noreply, socket}
  end

  def handle_event("open_settings", _params, socket) do
    Intent.notify({:open, :settings})
    {:noreply, socket}
  end

  def handle_event("redo", _params, socket) do
    Intent.notify({:history, :redo})
    {:noreply, socket}
  end

  # Only a key the button offered is taken (the params come from the browser).
  def handle_event("rekey", %{"sf" => sf, "mode" => mode}, socket) do
    case Enum.find(socket.assigns.key_suggestion.keys, &offered?(&1, sf, mode)) do
      %KeyFit{sf: sf, mode: mode} -> Intent.notify({:rekey, {sf, mode}})
      nil -> :ok
    end

    {:noreply, socket}
  end

  # Every note and rest, on both staves, and every tempo change.
  def handle_event("select_all", _params, socket) do
    Intent.notify({:session, &Session.select(&1, all_ids(&1), false)})
    {:noreply, socket}
  end

  # With nothing armed, the accidentals change the selected notes.
  def handle_event("set_accidental", %{"alter" => name}, socket) do
    %{armed: armed, selection: selection} = socket.assigns

    case {Arming.alter(name), armed} do
      {nil, _armed} ->
        :ok

      {alter, nil} ->
        Intent.notify({:edit, Commands.set_alter(selection, alter)})

      {alter, armed} ->
        Intent.notify({:palette, %{armed: Arming.set_accidental(armed, alter)}})
    end

    {:noreply, socket}
  end

  def handle_event("single_notes", _params, socket) do
    Intent.notify({:palette, %{armed: Arming.single_notes(socket.assigns.armed)}})
    {:noreply, socket}
  end

  # With nothing armed, the dot changes the selection.
  def handle_event("toggle_dot", _params, %{assigns: %{armed: nil}} = socket) do
    Intent.notify({:edit, Commands.toggle_dots(socket.assigns.selection)})
    {:noreply, socket}
  end

  def handle_event("toggle_dot", _params, socket) do
    Intent.notify({:palette, %{armed: Arming.toggle_dot(socket.assigns.armed)}})
    {:noreply, socket}
  end

  def handle_event("toggle_insert", _params, socket) do
    Intent.notify({:palette, %{insert?: !socket.assigns.insert?}})
    {:noreply, socket}
  end

  def handle_event("toggle_mode", params, socket) do
    Intent.notify({:mode, next_mode(params["mode"], socket.assigns.editor_mode)})
    {:noreply, socket}
  end

  def handle_event("toggle_rest", _params, socket) do
    %{armed: armed, row_kind: row_kind} = socket.assigns
    {row_kind, armed} = Arming.toggle_rest(row_kind, armed)
    Intent.notify({:palette, %{row_kind: row_kind, armed: armed}})
    {:noreply, socket}
  end

  def handle_event("undo", _params, socket) do
    Intent.notify({:history, :undo})
    {:noreply, socket}
  end

  # Anything else from the browser (malformed params) is ignored.
  def handle_event(_event, _params, socket), do: {:noreply, socket}

  @impl true
  @spec render(map()) :: Phoenix.LiveView.Rendered.t()
  # The strip (h-8), then the current mode's two rows of tools, each a
  # palette piece tall (h-10) in both modes, so switching modes doesn't move
  # the score. The tools get the full width, room for more later.
  def render(assigns) do
    ~H"""
    <div
      id="palette"
      role="toolbar"
      aria-label="Palette"
      phx-hook=".PaletteKeys"
      phx-target={@myself}
      data-mode={@editor_mode}
      class="sticky top-0 z-20 flex flex-col gap-1 border-b border-base-300 bg-base-100/95 px-1 py-2 backdrop-blur"
    >
      <%!-- Two equal sides around the middle: Save growing on the right
           never moves a button. --%>
      <div id="palette-strip" class="grid h-8 grid-cols-[1fr_auto_1fr] items-stretch gap-2">
        <div id="palette-strip-left" class="flex items-stretch gap-2">
          <.mode_switch editor_mode={@editor_mode} target={@myself} />
          {render_slot(@below_mode)}
        </div>
        <div id="palette-strip-middle" class="flex items-stretch gap-1">
          {render_slot(@below_trailing)}
          <.help_button />
        </div>
        <div id="palette-strip-right" class="flex items-stretch justify-end gap-1">
          {render_slot(@trailing)}
        </div>
      </div>
      <div
        id="palette-tools"
        class="grid grid-cols-[minmax(0,1fr)] grid-rows-[2.5rem_2.5rem] items-stretch gap-y-1"
      >
        <.edit_tools
          :if={@editor_mode == :edit}
          armed={@armed}
          row_kind={@row_kind}
          insert?={@insert?}
          beat={@beat}
          can_undo?={@can_undo?}
          can_redo?={@can_redo?}
          mode={@mode}
          key_suggestion={@key_suggestion}
          target={@myself}
        />
        {render_slot(@play_controls)}
      </div>
      <script :type={Phoenix.LiveView.ColocatedHook} name=".PaletteKeys">
        // The palette's keyboard shortcuts, sent to the palette. P works in
        // both modes; the rest only in Edit (data-mode). The score's own
        // keys are the score hook's.
        import {dialogOpen, keyId, typing} from "@/js/score_editor/keyboard"

        const VALUES = ["whole", "half", "quarter", "eighth", "sixteenth", "thirty_second",
                        "sixty_fourth", "hundred_twenty_eighth", "two_hundred_fifty_sixth"]
        const EDIT_KEYS = {
          "Ctrl+Z": "undo",
          "Ctrl+Shift+Z": "redo",
          "Ctrl+Y": "redo",
          "Ctrl+A": "select_all",
          "Insert": "toggle_insert",
          "0": "disarm",
          "B": "arm_beat",
          "R": "toggle_rest",
          ".": "toggle_dot",
          "T": "arm_tie"
        }

        export default {
          mounted() {
            this.onKey = (e) => {
              this.key(e)
            }
            window.addEventListener("keydown", this.onKey)
          },
          destroyed() {
            window.removeEventListener("keydown", this.onKey)
          },
          key(e) {
            if (typing(e) || dialogOpen() || e.altKey) return
            const id = keyId(e)
            if (id === "P") return this.send(e, "toggle_mode")
            if (this.el.dataset.mode !== "edit") return
            if (/^[1-9]$/.test(id)) return this.send(e, "arm_value", {value: VALUES[Number(id) - 1]})
            if (EDIT_KEYS[id]) return this.send(e, EDIT_KEYS[id])
          },
          send(e, event, payload = {}) {
            e.preventDefault()
            this.pushEventTo(this.el, event, payload)
          }
        }
      </script>
    </div>
    """
  end

  @impl true
  @spec update(map(), Phoenix.LiveView.Socket.t()) :: {:ok, Phoenix.LiveView.Socket.t()}
  def update(assigns, socket) do
    {:ok, assign(socket, Map.merge(@defaults, assigns))}
  end

  # Every note and rest and every tempo change in the session's score.
  defp all_ids(%Session{score: score, ctx: ctx}) do
    events = for entry <- Timeline.flatten(score, ctx), do: entry.event.id
    events ++ TempoEditing.ids(score)
  end

  defp next_mode("play", _current), do: :play
  defp next_mode("edit", _current), do: :edit
  defp next_mode(_toggle, :edit), do: :play
  defp next_mode(_toggle, :play), do: :edit

  # The browser sends the key as given in the button: sf as an integer (or
  # its text) and the mode's name.
  defp offered?(%KeyFit{sf: sf, mode: mode}, given_sf, given_mode) do
    to_string(sf) == to_string(given_sf) and Atom.to_string(mode) == given_mode
  end

  defp report_armed({:ok, armed}), do: Intent.notify({:palette, %{armed: armed}})
  defp report_armed(:error), do: :ok
end
