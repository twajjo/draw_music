defmodule DrawMusicWeb.Editor.MidiMenu do
  @moduledoc """
  The **MIDI** menu: playing notes in from a MIDI keyboard (see
  `plans/midi-input.md`). Shown only in browsers with Web MIDI.

  The menu turns MIDI on or off (turning it on asks the browser's
  permission), picks the keyboard, chooses the part the keys go into, and
  sets how long a played note is for this session (the user's preference
  to start with). The part shows only inside the menu: the button's label
  never changes, so it never moves its neighbours. Its colocated hook
  owns Web MIDI, through WEBMIDI.js: each key sounds at once on the
  instrument of the part keys go into, in both modes; in Edit mode the
  keys pressed within 50 ms of the first are gathered into one chord and
  reported. The on/off switch and the chosen keyboard are remembered in
  the browser.

  A standalone LiveComponent: the keyboard list, the switch and the
  connection light are the browser's, so the server leaves them alone.

  ## Inputs
    * `:id`: the menu's id.
    * `:editor_mode`: `:edit` or `:play` (in Play mode keys only sound).
    * `:midi_length`: this session's length rule, `:picked` or `:held`.
    * `:parts`: the score's parts, to choose from.
    * `:midi_part`: the part keys go into now
      (`DrawMusicWeb.EditorSupport.KeyEntry.entry_part/2`).
    * `:recording?`: whether a take is being recorded
      (`DrawMusicWeb.Editor.MidiRecorder`); keys then go to the take, not
      to step entry, and the Recording settings are locked.
    * `:record_click?`, `:record_count_in`, `:record_grid`: this session's
      Recording settings (`DrawMusicWeb.Editor.RecordingSettings`).

  ## Messages to the parent
  Through `DrawMusicWeb.Editor.Intent`:
    * `{:keys, keys}`: keys played in Edit mode
      (`DrawMusicWeb.EditorSupport.KeysPlayed`).
    * `{:palette, %{midi_length: rule}}`: the length rule chosen for the
      session.
    * `{:palette, %{midi_part_id: id}}`: the part chosen for the session,
      one of `:parts`.
    * `{:palette, %{record_click?: on?}}`, `{:palette, %{record_count_in: bars}}`,
      `{:palette, %{record_grid: grid}}`: a Recording setting chosen.
  """

  use DrawMusicWeb, :live_component

  alias DrawMusicWeb.Dropdown
  alias DrawMusicWeb.Editor.{Intent, RecordingSettings}
  alias DrawMusicWeb.EditorSupport.KeysPlayed

  @lengths [
    {:picked, "Picked value", "As long as the value picked in the palette"},
    {:held, "As held",
     "As long as you hold the keys, to the nearest value from a whole note to a 16th"}
  ]

  @impl true
  @spec handle_event(String.t(), map(), Phoenix.LiveView.Socket.t()) ::
          {:noreply, Phoenix.LiveView.Socket.t()}
  def handle_event("play_keys", params, %{assigns: %{editor_mode: :edit}} = socket) do
    with {:ok, keys} <- KeysPlayed.parse(params), do: Intent.notify({:keys, keys})
    {:noreply, socket}
  end

  def handle_event("set_length", %{"length" => length}, socket) when length in ~w(picked held) do
    Intent.notify({:palette, %{midi_length: String.to_existing_atom(length)}})
    {:noreply, socket}
  end

  def handle_event("set_part", %{"part" => id}, socket) do
    if Enum.any?(socket.assigns.parts, &(&1.id == id)) do
      Intent.notify({:palette, %{midi_part_id: id}})
    end

    {:noreply, socket}
  end

  def handle_event(
        "set_record",
        %{"field" => field, "value" => value},
        %{assigns: %{recording?: false}} = socket
      ) do
    with {:ok, change} <- record_change(field, value), do: Intent.notify({:palette, change})
    {:noreply, socket}
  end

  def handle_event(_event, _params, socket), do: {:noreply, socket}

  @impl true
  @spec render(map()) :: Phoenix.LiveView.Rendered.t()
  def render(assigns) do
    assigns = assign(assigns, :lengths, @lengths)

    ~H"""
    <div
      id={@id}
      phx-hook=".MidiMenu"
      phx-target={@myself}
      data-mode={@editor_mode}
      data-length={@midi_length}
      data-recording={to_string(@recording?)}
      data-part={@midi_part && @midi_part.id}
      class="hidden"
    >
      <Dropdown.dropdown id={"#{@id}-dropdown"} class="dropdown-end">
        <:summary
          id={"#{@id}-button"}
          title="Play notes in from a MIDI keyboard"
          class="btn btn-sm h-full gap-1.5 border-base-300"
        >
          <span id={"#{@id}-light"} phx-update="ignore" class="contents">
            <span data-light class="size-2 rounded-full bg-base-content/30"></span>
          </span>
          MIDI capture
        </:summary>
        <div class="dropdown-content z-30 mt-1 w-72 space-y-3 rounded-box border border-base-300 bg-base-100 p-3 shadow-lg">
          <div id={"#{@id}-device"} phx-update="ignore" class="space-y-2">
            <label class="flex items-center justify-between gap-2 text-sm">
              Use a MIDI keyboard
              <input data-switch type="checkbox" class="toggle toggle-primary toggle-sm" />
            </label>
            <label class="block space-y-1 text-sm">
              <span class="opacity-70">Keyboard</span>
              <select data-inputs class="select select-sm w-full" disabled>
                <option value="">None found</option>
              </select>
            </label>
            <p data-status class="text-xs opacity-70"></p>
          </div>
          <.part_choice id={@id} parts={@parts} midi_part={@midi_part} target={@myself} />
          <div class="space-y-1">
            <p class="text-sm opacity-70">Length of a played note, for now</p>
            <div id={"#{@id}-length"} class="join w-full" role="radiogroup">
              <button
                :for={{length, label, hint} <- @lengths}
                id={"#{@id}-length-#{length}"}
                type="button"
                title={hint}
                role="radio"
                aria-checked={to_string(@midi_length == length)}
                disabled={@editor_mode != :edit}
                phx-click="set_length"
                phx-value-length={length}
                phx-target={@myself}
                class={[
                  "join-item btn btn-sm grow",
                  if(@midi_length == length, do: "btn-primary", else: "btn-ghost")
                ]}
              >
                {label}
              </button>
            </div>
          </div>
          <RecordingSettings.recording_settings
            id={@id}
            click?={@record_click?}
            count_in={@record_count_in}
            grid={@record_grid}
            disabled?={@recording? or @editor_mode != :edit}
            target={@myself}
          />
        </div>
      </Dropdown.dropdown>
      <script :type={Phoenix.LiveView.ColocatedHook} name=".MidiMenu">
        // Web MIDI through WEBMIDI.js. The menu shows only where the browser
        // has Web MIDI. Each key sounds at once on the instrument of the part
        // keys go into (data-part); in Edit mode (data-mode) keys pressed
        // within CHORD_WINDOW_MS of the first form one chord, sent as "play_keys": at once after the
        // window for the picked length, or when the last of its keys is let
        // go, with how long they were held, for the held length
        // (data-length). The switch and the keyboard are remembered here.
        import {WebMidi} from "webmidi"
        import {sharedAudio} from "@/js/score_editor/audio"

        const CHORD_WINDOW_MS = 50
        const SOUND_SECONDS = 0.8
        const STORE_ON = "drawmusic:midi-on"
        const STORE_INPUT = "drawmusic:midi-input"

        const remembered = (key) => {
          try {
            return window.localStorage.getItem(key)
          } catch (_error) {
            return null
          }
        }

        const remember = (key, value) => {
          try {
            window.localStorage.setItem(key, value)
          } catch (_error) {
            // A private window may refuse; the choice just isn't kept.
          }
        }

        export default {
          mounted() {
            if (!navigator.requestMIDIAccess) return
            this.el.classList.remove("hidden")

            this.switch = this.el.querySelector("[data-switch]")
            this.select = this.el.querySelector("[data-inputs]")
            this.status = this.el.querySelector("[data-status]")
            this.light = this.el.querySelector("[data-light]")
            this.input = null
            this.chord = null

            this.onNoteOn = (event) => {
              this.press(event.note.number)
            }
            this.onNoteOff = (event) => {
              this.release(event.note.number)
            }
            this.onDevices = () => {
              this.listInputs()
            }

            this.switch.addEventListener("change", () => {
              remember(STORE_ON, this.switch.checked ? "on" : "off")
              this.switch.checked ? this.enable() : this.disable()
            })
            this.select.addEventListener("change", () => {
              remember(STORE_INPUT, this.select.value)
              this.useInput(this.select.value)
            })

            if (remembered(STORE_ON) === "on") {
              this.switch.checked = true
              this.enable()
            }
          },

          // A patch puts the server's class (hidden) back, so it is taken off
          // again. A take starting takes the keys: a chord still held from
          // before is never sent.
          updated() {
            if (!navigator.requestMIDIAccess) return
            this.el.classList.remove("hidden")
            if (this.el.dataset.recording === "true" && this.chord) {
              this.chord.sent = true
              this.chord = null
            }
          },

          destroyed() {
            this.disable()
          },

          async enable() {
            try {
              await WebMidi.enable()
            } catch (_error) {
              this.switch.checked = false
              this.show("The browser didn't allow MIDI.", false)
              return
            }
            WebMidi.addListener("connected", this.onDevices)
            WebMidi.addListener("disconnected", this.onDevices)
            this.listInputs()
          },

          disable() {
            this.useInput(null)
            if (WebMidi.enabled) {
              WebMidi.removeListener("connected", this.onDevices)
              WebMidi.removeListener("disconnected", this.onDevices)
              WebMidi.disable()
            }
            if (this.select) this.fillInputs([])
            if (this.status) this.show("", false)
          },

          // The keyboards there are now; the remembered one is used if it's
          // there, else the first.
          listInputs() {
            const inputs = WebMidi.inputs
            this.fillInputs(inputs)
            const wanted = remembered(STORE_INPUT)
            const chosen = inputs.find((input) => input.id === wanted) || inputs[0]
            this.useInput(chosen ? chosen.id : null)
          },

          fillInputs(inputs) {
            this.select.replaceChildren()
            if (inputs.length === 0) {
              this.select.append(new Option("None found", ""))
            }
            for (const input of inputs) this.select.append(new Option(input.name, input.id))
            this.select.disabled = inputs.length === 0
          },

          useInput(id) {
            if (this.input) {
              this.input.removeListener("noteon", this.onNoteOn)
              this.input.removeListener("noteoff", this.onNoteOff)
            }
            this.input = id ? WebMidi.getInputById(id) : null
            this.chord = null
            if (this.input) {
              this.select.value = id
              this.input.addListener("noteon", this.onNoteOn)
              this.input.addListener("noteoff", this.onNoteOff)
              this.show(`Listening to ${this.input.name}`, true)
            } else if (this.status && this.switch && this.switch.checked) {
              this.show("Connect a MIDI keyboard", false)
            }
          },

          show(message, connected) {
            this.status.textContent = message
            this.light.classList.toggle("bg-success", connected)
            this.light.classList.toggle("bg-base-content/30", !connected)
          },

          press(midi) {
            sharedAudio().preview([midi], SOUND_SECONDS, this.el.dataset.part)
            // While a take records (data-recording), the recorder has the keys.
            if (this.el.dataset.mode !== "edit" || this.el.dataset.recording === "true") return

            const now = performance.now()
            if (this.chord && now - this.chord.startedAt <= CHORD_WINDOW_MS) {
              this.chord.notes.add(midi)
              this.chord.down.add(midi)
              return
            }
            if (this.chord && this.chord.down.size > 0 && this.el.dataset.length === "held") {
              // A new press while the last chord is still held: that one is
              // timed up to now.
              this.send(this.chord, now)
            }
            this.chord = {startedAt: now, notes: new Set([midi]), down: new Set([midi])}
            if (this.el.dataset.length !== "held") {
              const chord = this.chord
              setTimeout(() => {
                this.send(chord, null)
              }, CHORD_WINDOW_MS)
            }
          },

          release(midi) {
            const chord = this.chord
            if (!chord || !chord.down.has(midi)) return
            chord.down.delete(midi)
            if (chord.down.size === 0 && this.el.dataset.length === "held") {
              this.send(chord, performance.now())
            }
          },

          // Each chord is sent once.
          send(chord, endedAt) {
            if (chord.sent) return
            chord.sent = true
            const notes = Array.from(chord.notes)
            const payload = endedAt === null ? {notes} : {notes, held_ms: Math.round(endedAt - chord.startedAt)}
            this.pushEventTo(this.el, "play_keys", payload)
          }
        }
      </script>
    </div>
    """
  end

  attr :id, :string, required: true
  attr :parts, :list, required: true
  attr :midi_part, :any, required: true
  attr :target, :any, required: true
  # The part the keys go into, of the score's parts; with one, nothing to
  # choose.
  defp part_choice(assigns) do
    ~H"""
    <form id={"#{@id}-part-form"} phx-change="set_part" phx-target={@target} class="space-y-1">
      <label for={"#{@id}-part"} class="block text-sm opacity-70">Into part</label>
      <select
        id={"#{@id}-part"}
        name="part"
        disabled={length(@parts) < 2}
        class="select select-sm w-full"
      >
        <option
          :for={part <- @parts}
          value={part.id}
          selected={@midi_part && part.id == @midi_part.id}
        >
          {part.name}
        </option>
      </select>
      <p :if={length(@parts) < 2} class="text-xs opacity-70">Add parts with the Parts button</p>
    </form>
    """
  end

  # A Recording setting chosen, as the palette change it makes.
  defp record_change("click", value) when value in ~w(on off) do
    {:ok, %{record_click?: value == "on"}}
  end

  defp record_change("count_in", value) when value in ~w(0 1 2) do
    {:ok, %{record_count_in: String.to_integer(value)}}
  end

  defp record_change("grid", value) when value in ~w(quarter eighth sixteenth) do
    {:ok, %{record_grid: String.to_existing_atom(value)}}
  end

  defp record_change(_field, _value), do: :error
end
