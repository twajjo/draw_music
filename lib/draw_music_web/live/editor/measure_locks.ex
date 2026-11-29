defmodule DrawMusicWeb.Editor.MeasureLocks do
  @moduledoc """
  Locking measures, over the score in Edit mode (see
  `plans/measure-locks.md`): a lock beside each bar's ⊕/⊖, the locked run
  tinted with its locks closed, and a small menu on a locked bar's lock
  (right-click): refuse or drop music pushed past the run, or unlock all.

  A click on a lock locks the bar, adds a neighbour to the run, starts a
  new run elsewhere, or unlocks a bar at either end of the run
  (`DrawMusic.Music.Session.lock_measure/2`). The menu is the component's
  own; its colocated hook opens it on a right-click, before the score's
  own right-click menu sees it.

  ## Inputs
    * `:id`: the component's id.
    * `:session`: the `DrawMusic.Music.Session` (its score and lock).
    * `:engraved`: the engraved score, to place the locks and the tint.

  ## Messages to the parent
  Through `DrawMusicWeb.Editor.Intent`:
    * `{:session, fun}`: the lock changed (`Session.lock_measure/2`,
      `set_lock_overflow/2`, `unlock_all/1`).
    * `{:flash, :error, message}`: a bar in the middle of the run can't be
      unlocked.
  """

  use DrawMusicWeb, :live_component

  alias DrawMusic.Music.{MeasureLock, Session}
  alias DrawMusicWeb.{BarTint, EditorComponents, ScoreComponents}
  alias DrawMusicWeb.Editor.Intent

  # Clear of the bar's ⊕/⊖ buttons, which sit at its top-left.
  @lock_offset "3.25rem"

  @impl true
  @spec handle_event(String.t(), map(), Phoenix.LiveView.Socket.t()) ::
          {:noreply, Phoenix.LiveView.Socket.t()}
  def handle_event("close_menu", _params, socket),
    do: {:noreply, assign(socket, :menu_index, nil)}

  def handle_event("lock", %{"index" => index}, socket) do
    with {:ok, index} <- bar_index(index, socket) do
      case Session.lock_measure(socket.assigns.session, index) do
        {:ok, _session} ->
          Intent.notify({:session, &locked(&1, index)})

        {:error, :middle_of_run} ->
          Intent.notify({:flash, :error, "Unlock the bars at either end of the run first"})
      end
    end

    {:noreply, socket}
  end

  def handle_event("open_menu", %{"index" => index}, socket) do
    case bar_index(index, socket) do
      {:ok, index} -> {:noreply, assign(socket, :menu_index, locked_index(socket, index))}
      :error -> {:noreply, socket}
    end
  end

  def handle_event("overflow", %{"rule" => rule}, socket) when rule in ~w(refuse drop) do
    overflow = String.to_existing_atom(rule)
    Intent.notify({:session, &Session.set_lock_overflow(&1, overflow)})
    {:noreply, assign(socket, :menu_index, nil)}
  end

  def handle_event("unlock_all", _params, socket) do
    Intent.notify({:session, &Session.unlock_all/1})
    {:noreply, assign(socket, :menu_index, nil)}
  end

  def handle_event(_event, _params, socket), do: {:noreply, socket}

  @impl true
  @spec mount(Phoenix.LiveView.Socket.t()) :: {:ok, Phoenix.LiveView.Socket.t()}
  def mount(socket), do: {:ok, assign(socket, :menu_index, nil)}

  @impl true
  @spec render(map()) :: Phoenix.LiveView.Rendered.t()
  def render(assigns) do
    %{session: session, engraved: engraved} = assigns

    assigns =
      assign(assigns,
        bars: EditorComponents.bar_controls(engraved),
        run: MeasureLock.run(session.lock, session.score),
        tints: tints(engraved, MeasureLock.run(session.lock, session.score)),
        overflow: session.lock && session.lock.overflow,
        offset: @lock_offset
      )

    ~H"""
    <div
      id={@id}
      phx-hook=".MeasureLocks"
      phx-target={@myself}
      class="pointer-events-none absolute inset-0"
    >
      <div
        :for={tint <- @tints}
        id={"measure-#{tint.index}-locked"}
        class="absolute rounded-sm bg-primary/10"
        style={"left: #{tint.left}%; width: #{tint.width}%; top: #{tint.top}%; height: #{tint.height}%"}
      >
      </div>
      <button
        :for={bar <- @bars}
        id={"measure-#{bar.index}-lock"}
        type="button"
        data-lock={bar.index}
        title={lock_title(@run, bar.index)}
        aria-label={lock_title(@run, bar.index)}
        aria-pressed={to_string(locked?(@run, bar.index))}
        phx-click="lock"
        phx-value-index={bar.index}
        phx-target={@myself}
        class={[
          "btn btn-ghost btn-xs btn-square pointer-events-auto absolute -translate-y-1/2 transition-opacity hover:opacity-100",
          if(locked?(@run, bar.index), do: "text-primary opacity-90", else: "opacity-25")
        ]}
        style={"left: calc(#{bar.left}% + #{@offset}); top: #{bar.top}%"}
      >
        <.icon
          name={
            if(locked?(@run, bar.index), do: "hero-lock-closed-mini", else: "hero-lock-open-mini")
          }
          class="size-4"
        />
      </button>
      <.lock_menu
        :if={@menu_index}
        bar={Enum.find(@bars, &(&1.index == @menu_index))}
        overflow={@overflow}
        offset={@offset}
        target={@myself}
      />
      <script :type={Phoenix.LiveView.ColocatedHook} name=".MeasureLocks">
        // A right-click on a locked bar's lock opens the lock's menu, and
        // the score's own right-click menu never sees it.
        export default {
          mounted() {
            this.onContextMenu = (event) => {
              const lock = event.target.closest("[data-lock]")
              if (!lock || lock.getAttribute("aria-pressed") !== "true") return
              event.preventDefault()
              event.stopPropagation()
              this.pushEventTo(this.el, "open_menu", {index: lock.dataset.lock})
            }
            this.el.addEventListener("contextmenu", this.onContextMenu)
          },

          destroyed() {
            this.el.removeEventListener("contextmenu", this.onContextMenu)
          }
        }
      </script>
    </div>
    """
  end

  defp bar_index(index, socket) do
    with {index, ""} <- Integer.parse(to_string(index)),
         true <- index >= 0 and index < length(socket.assigns.session.score.measures) do
      {:ok, index}
    else
      _ -> :error
    end
  end

  attr :bar, DrawMusicWeb.BarControl, required: true
  attr :overflow, :atom, required: true
  attr :offset, :string, required: true
  attr :target, :any, required: true

  # The locked run's menu, under the lock it was opened from.
  defp lock_menu(assigns) do
    ~H"""
    <div
      id="lock-menu"
      role="menu"
      phx-click-away="close_menu"
      phx-window-keydown="close_menu"
      phx-key="Escape"
      phx-target={@target}
      class="pointer-events-auto absolute z-30 mt-4 w-64 space-y-1 rounded-box border border-base-300 bg-base-100 p-2 text-sm shadow-lg"
      style={"left: calc(#{@bar.left}% + #{@offset}); top: #{@bar.top}%"}
    >
      <p class="px-2 text-xs opacity-60">Music pushed past the locked bars</p>
      <button
        :for={{rule, label} <- [refuse: "Is refused", drop: "Is dropped"]}
        id={"lock-menu-#{rule}"}
        type="button"
        role="menuitemradio"
        aria-checked={to_string(@overflow == rule)}
        phx-click="overflow"
        phx-value-rule={rule}
        phx-target={@target}
        class={[
          "flex w-full items-center gap-2 rounded px-2 py-1 text-left transition-colors hover:bg-base-200",
          @overflow == rule && "font-medium"
        ]}
      >
        <.icon
          name={if(@overflow == rule, do: "hero-check-mini", else: "hero-minus-mini")}
          class="size-4"
        />
        {label}
      </button>
      <div class="border-t border-base-300 pt-1">
        <button
          id="lock-menu-unlock-all"
          type="button"
          role="menuitem"
          phx-click="unlock_all"
          phx-target={@target}
          class="flex w-full items-center gap-2 rounded px-2 py-1 text-left transition-colors hover:bg-base-200"
        >
          <.icon name="hero-lock-open-mini" class="size-4" /> Unlock all
        </button>
      </div>
    </div>
    """
  end

  defp lock_title(run, index), do: lock_title(locked?(run, index))

  defp lock_title(true = _locked?) do
    "Locked: edits can't move music into, out of or through these bars. " <>
      "Click to unlock (at either end); right-click for more"
  end

  defp lock_title(false), do: "Lock this bar: edits then keep music inside the locked bars"

  defp locked(session, index) do
    case Session.lock_measure(session, index) do
      {:ok, session} -> session
      {:error, _reason} -> session
    end
  end

  defp locked?(nil, _index), do: false
  defp locked?({first, last}, index), do: index >= first and index <= last

  # The bar whose menu opens: only a locked one has a menu.
  defp locked_index(socket, index) do
    %{session: session} = socket.assigns

    case MeasureLock.locked?(session.lock, session.score, index) do
      true -> index
      false -> nil
    end
  end

  # The locked bars' boxes, in percent of the score's box.
  defp tints(_engraved, nil), do: []

  defp tints(engraved, {first, last}) do
    padding = ScoreComponents.padding()
    total_width = engraved.width + 2 * padding

    for system <- engraved.systems, m <- system.measures, m.index >= first and m.index <= last do
      %BarTint{
        index: m.index,
        left: (m.x + padding) / total_width * 100,
        width: m.width / total_width * 100,
        top: system.top / engraved.height * 100,
        height: (system.bottom - system.top) / engraved.height * 100
      }
    end
  end
end
