defmodule DrawMusicWeb.Editor.MidiRecorder do
  @moduledoc """
  The **Record** button: playing a MIDI keyboard in time against a
  metronome click, written into the part chosen under "Into part" (see
  `plans/midi-recording-design.md`). Shown only in browsers with Web MIDI.

  Record starts a take at the start of the cursor's bar (the score's start
  with no cursor). The server sends the click schedule
  (`DrawMusic.Music.Metronome`); the colocated hook plays it on the audio
  clock after the count-in, times every key from WEBMIDI.js's timestamps,
  and on Stop (or Escape) sends the take back. The button is one width,
  whether it reads Record or Stop, so it never moves its neighbours.

  A standalone LiveComponent: whether a keyboard is connected is the
  browser's, so the hook disables the button while none is.

  ## Inputs
    * `:id`: the recorder's id.
    * `:editor_mode`: `:edit` or `:play` (recording only in Edit mode).
    * `:score`, `:ctx`: the score and its context, for the click schedule.
    * `:cursor`: the cursor's tick, or nil.
    * `:recording?`: whether a take is being recorded.
    * `:click?`: whether the click sounds (it keeps time either way).
    * `:count_in_bars`: bars of count-in, 0 to 2.

  ## Messages to the parent
  Through `DrawMusicWeb.Editor.Intent`:
    * `{:palette, %{recording?: true | false}}`: a take started or ended.
    * `{:take, take}`: the take played (`DrawMusicWeb.EditorSupport.Take`),
      when it is well formed.
  """

  use DrawMusicWeb, :live_component

  alias DrawMusic.Music.{Click, Context, Metronome, Score, Timeline}
  alias DrawMusicWeb.Editor.Intent
  alias DrawMusicWeb.EditorSupport.Take

  @impl true
  @spec handle_event(String.t(), map(), Phoenix.LiveView.Socket.t()) ::
          {:noreply, Phoenix.LiveView.Socket.t()}
  def handle_event(
        "start",
        _params,
        %{assigns: %{editor_mode: :edit, recording?: false, from_tick: nil}} = socket
      ) do
    %{score: score, ctx: ctx, cursor: cursor, count_in_bars: count_in_bars} = socket.assigns
    from_tick = from_tick(score, ctx, cursor)
    metronome = Metronome.schedule(score, ctx, from_tick, count_in_bars)
    Intent.notify({:palette, %{recording?: true}})

    {:noreply,
     socket
     |> assign(:from_tick, from_tick)
     |> push_event("recorder:start", start_payload(metronome, socket.assigns.click?))}
  end

  def handle_event("stop", _params, %{assigns: %{recording?: true}} = socket) do
    {:noreply, push_event(socket, "recorder:stop", %{})}
  end

  def handle_event("take", params, %{assigns: %{from_tick: from_tick}} = socket)
      when is_integer(from_tick) do
    with {:ok, take} <- Take.parse(params, from_tick), do: Intent.notify({:take, take})
    Intent.notify({:palette, %{recording?: false}})
    {:noreply, assign(socket, :from_tick, nil)}
  end

  def handle_event(_event, _params, socket), do: {:noreply, socket}

  @impl true
  @spec mount(Phoenix.LiveView.Socket.t()) :: {:ok, Phoenix.LiveView.Socket.t()}
  def mount(socket) do
    {:ok, assign(socket, :from_tick, nil)}
  end

  @impl true
  @spec render(map()) :: Phoenix.LiveView.Rendered.t()
  def render(assigns) do
    ~H"""
    <div
      id={@id}
      phx-hook=".MidiRecorder"
      phx-target={@myself}
      data-mode={@editor_mode}
      data-recording={to_string(@recording?)}
      class="hidden"
    >
      <button
        id={"#{@id}-button"}
        type="button"
        title="Record from the MIDI keyboard in time, to a click"
        disabled={@editor_mode != :edit}
        phx-click={if(@recording?, do: "stop", else: "start")}
        phx-target={@myself}
        class="btn btn-sm h-full w-20 justify-start gap-1.5 border-base-300"
      >
        <.light id={"#{@id}-light"} on?={@recording?} />
        {if(@recording?, do: "Stop", else: "Record")}
      </button>
      <script :type={Phoenix.LiveView.ColocatedHook} name=".MidiRecorder">
        // The take, in the browser. On "recorder:start" the clicks play on the
        // audio clock (Metronome) and every key on every enabled MIDI input is
        // timed, [midi, on_ms, off_ms], from the take's start; on
        // "recorder:stop" or Escape, keys still held end now and the take goes
        // back as "take". Keys sound through the MIDI menu's hook, as ever.
        import {WebMidi} from "webmidi"
        import {sharedAudio} from "@/js/score_editor/audio"
        import {Metronome} from "@/js/score_editor/metronome"

        // Time to set the clicks going before the count-in's first (ms).
        const LEAD_MS = 100
        // WebMidi.disable() (the MIDI menu's switch) drops every listener on
        // WebMidi, this hook's too; so whether a keyboard is there is checked
        // on a timer rather than told (ms).
        const CHECK_EVERY_MS = 1000

        export default {
          mounted() {
            if (!navigator.requestMIDIAccess) return
            this.button = this.el.querySelector("button")
            this.take = null
            this.starting = null
            this.wasRecording = false
            this.show()

            this.onNoteOn = (event) => {
              this.press(event.note.number, event.timestamp)
            }
            this.onNoteOff = (event) => {
              this.release(event.note.number, event.timestamp)
            }
            this.onKey = (event) => {
              if (event.key === "Escape" && this.recording()) this.finish()
            }

            // Pressing Record is the gesture browsers want before audio.
            this.button.addEventListener("click", () => {
              sharedAudio().unlock()
            })
            window.addEventListener("keydown", this.onKey)
            this.handleEvent("recorder:start", (schedule) => {
              this.begin(schedule)
            })
            this.handleEvent("recorder:stop", () => {
              this.finish()
            })
            this.check = setInterval(() => {
              this.refresh()
            }, CHECK_EVERY_MS)
            this.refresh()
          },

          // A patch puts the server's class (hidden) back, so it is taken off
          // again. The server ending a take it started (leaving Edit mode)
          // drops it.
          updated() {
            if (!this.button) return
            this.show()
            const recording = this.el.dataset.recording === "true"
            if (this.wasRecording && !recording) this.abandon()
            this.wasRecording = recording
            this.refresh()
          },

          destroyed() {
            clearInterval(this.check)
            window.removeEventListener("keydown", this.onKey)
            this.abandon()
          },

          show() {
            this.el.classList.remove("hidden")
          },

          recording() {
            return this.take || this.starting || this.el.dataset.recording === "true"
          },

          // Record needs Edit mode and a keyboard; Stop is always there.
          refresh() {
            if (!this.button) return
            const ready = WebMidi.enabled && WebMidi.inputs.length > 0
            const recording = this.el.dataset.recording === "true"
            this.button.disabled = !recording && (this.el.dataset.mode !== "edit" || !ready)
          },

          // Starts a take, after any earlier one is dropped. `starting` marks
          // this start while the audio unlocks: a Stop, a drop or the hook
          // going away meanwhile clears it, and the take never starts.
          async begin({clicks, beat_ms_after, beats_per_bar, sounding}) {
            this.abandon()
            const starting = {}
            this.starting = starting
            const audio = sharedAudio()

            try {
              await audio.unlock()
            } catch (_error) {
              if (this.starting === starting) this.finish()
              return
            }
            if (this.starting !== starting) return
            this.starting = null

            // The count-in, and time for the first click to be heard.
            const countInMs = clicks.length > 0 ? Math.max(0, -clicks[0][0]) : 0
            const startPerfMs = performance.now() + countInMs + LEAD_MS + audio.outputLatencyMs()

            this.take = {startPerfMs, notes: [], held: new Map()}
            this.inputs = WebMidi.enabled ? [...WebMidi.inputs] : []
            for (const input of this.inputs) {
              input.addListener("noteon", this.onNoteOn)
              input.addListener("noteoff", this.onNoteOff)
            }
            this.metronome = new Metronome(audio, {
              clicks,
              beatMsAfter: beat_ms_after,
              beatsPerBar: beats_per_bar,
              startPerfMs,
              sounding,
            })
            this.metronome.start()
          },

          press(midi, atPerfMs) {
            if (!this.take) return
            // A key struck again before it was let go ends there.
            this.release(midi, atPerfMs)
            this.take.held.set(midi, Math.round(atPerfMs - this.take.startPerfMs))
          },

          release(midi, atPerfMs) {
            if (!this.take || !this.take.held.has(midi)) return
            const onMs = this.take.held.get(midi)
            this.take.held.delete(midi)
            const offMs = Math.round(atPerfMs - this.take.startPerfMs)
            this.take.notes.push([midi, onMs, Math.max(onMs, offMs)])
          },

          // Sends the take back; with none under way (stopped before it
          // started, or it couldn't start), an empty one, so the editor
          // still leaves recording.
          finish() {
            const notes = this.take ? this.endHeld() : []
            this.abandon()
            this.pushEventTo(this.el, "take", {notes})
          },

          // The take's notes, keys still held ending now.
          endHeld() {
            const now = performance.now()
            for (const midi of [...this.take.held.keys()]) this.release(midi, now)
            return this.take.notes
          },

          abandon() {
            if (this.metronome) this.metronome.stop()
            for (const input of this.inputs || []) {
              input.removeListener("noteon", this.onNoteOn)
              input.removeListener("noteoff", this.onNoteOff)
            }
            this.metronome = null
            this.inputs = []
            this.take = null
            this.starting = null
          },
        }
      </script>
    </div>
    """
  end

  # A take the editor ended itself (leaving Edit mode) is over: one sent
  # back after that is ignored. Only the change from recording to not
  # counts, so a render before the editor has seen Record keeps the take.
  @impl true
  @spec update(map(), Phoenix.LiveView.Socket.t()) :: {:ok, Phoenix.LiveView.Socket.t()}
  def update(assigns, socket) do
    socket =
      case {socket.assigns[:recording?], assigns[:recording?]} do
        {true, false} -> assign(socket, :from_tick, nil)
        _unchanged -> socket
      end

    {:ok, assign(socket, assigns)}
  end

  # Where a take starts: the start of the cursor's bar, the score's end
  # past its last bar, or the start with no cursor.
  @spec from_tick(Score.t(), Context.t(), non_neg_integer() | nil) :: non_neg_integer()
  defp from_tick(_score, _ctx, nil), do: 0

  defp from_tick(score, ctx, cursor) do
    case Timeline.bar_at(Timeline.bars(score, ctx), cursor) do
      {start_tick, _capacity_ticks} -> start_tick
      nil -> Timeline.end_tick(score, ctx)
    end
  end

  attr :id, :string, required: true
  attr :on?, :boolean, required: true
  # Red and pulsing while a take records.
  defp light(assigns) do
    ~H"""
    <span
      id={@id}
      class={[
        "size-2 shrink-0 rounded-full",
        if(@on?, do: "animate-pulse bg-error", else: "bg-base-content/30")
      ]}
    ></span>
    """
  end

  # The schedule as the hook takes it: each click `[at_ms, accent?]`.
  defp start_payload(%Metronome{} = metronome, sounding?) do
    %{
      clicks: Enum.map(metronome.clicks, fn %Click{} = click -> [click.at_ms, click.accent?] end),
      beat_ms_after: metronome.beat_ms_after,
      beats_per_bar: metronome.beats_per_bar,
      sounding: sounding?
    }
  end
end
