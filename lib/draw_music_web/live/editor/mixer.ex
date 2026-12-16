defmodule DrawMusicWeb.Editor.Mixer do
  @moduledoc """
  The **Mixer** (Play mode): how each part is heard while the editor is
  open, for listening only. A button opens a popover with one row per part,
  in score order: **M** mutes it, **S** solos it, and a slider sets its
  volume. Nothing is saved, and exports ignore it (see
  `plans/part-mixer-design.md`).

  A standalone LiveComponent: it keeps no state of its own. Each change is
  worked out from `:mix` and reported, and comes back as the new `:mix`.

  ## Inputs
    * `:id`: the Mixer's id.
    * `:parts`: the score's parts.
    * `:mix`: the mix now (`DrawMusicWeb.Score.Mix`). It may remember
      parts no longer there (one may come back by Undo); only `:parts`
      are shown.

  ## Messages to the parent
  Through `DrawMusicWeb.Editor.Intent`:
    * `{:mix, mix}`: the mix after a change.
  """

  use DrawMusicWeb, :live_component

  alias DrawMusicWeb.Dropdown
  alias DrawMusicWeb.Editor.Intent
  alias DrawMusicWeb.Score.{Mix, PartMix}

  @doc "A part's row: its name, M, S and the volume slider."
  attr :id, :string, required: true
  attr :part, :any, required: true, doc: "the part (`DrawMusic.Music.Part`)"
  attr :part_mix, PartMix, required: true
  attr :target, :any, required: true

  @spec part_row(map()) :: Phoenix.LiveView.Rendered.t()
  def part_row(assigns) do
    ~H"""
    <li id={@id} class="flex items-center gap-2">
      <span class="min-w-0 grow truncate text-sm" title={@part.name}>{@part.name}</span>
      <.switch
        id={"#{@id}-mute"}
        label="M"
        title={"Mute #{@part.name}"}
        on?={@part_mix.muted?}
        event="toggle_mute"
        part_id={@part.id}
        target={@target}
      />
      <.switch
        id={"#{@id}-solo"}
        label="S"
        title={"Solo #{@part.name}"}
        on?={@part_mix.solo?}
        event="toggle_solo"
        part_id={@part.id}
        target={@target}
      />
      <.volume
        id={"#{@id}-volume"}
        part={@part}
        volume_percent={@part_mix.volume_percent}
        target={@target}
      />
    </li>
    """
  end

  @doc "A small on/off button (M or S)."
  attr :id, :string, required: true
  attr :label, :string, required: true
  attr :title, :string, required: true
  attr :on?, :boolean, required: true
  attr :event, :string, required: true
  attr :part_id, :string, required: true
  attr :target, :any, required: true

  @spec switch(map()) :: Phoenix.LiveView.Rendered.t()
  def switch(assigns) do
    ~H"""
    <button
      id={@id}
      type="button"
      title={@title}
      aria-label={@title}
      aria-pressed={to_string(@on?)}
      phx-click={@event}
      phx-value-part={@part_id}
      phx-target={@target}
      class={[
        "btn btn-xs btn-square font-semibold transition-colors",
        if(@on?, do: "btn-primary", else: "btn-ghost border-base-300")
      ]}
    >
      {@label}
    </button>
    """
  end

  @doc """
  A part's volume slider. The core `<.input>` has no range type, so the
  slider is a plain input in its own form.
  """
  attr :id, :string, required: true
  attr :part, :any, required: true
  attr :volume_percent, :integer, required: true
  attr :target, :any, required: true

  @spec volume(map()) :: Phoenix.LiveView.Rendered.t()
  def volume(assigns) do
    assigns = assign(assigns, :form, to_form(%{"part" => assigns.part.id}, as: :mix))

    ~H"""
    <.form for={@form} id={@id} phx-change="set_volume" phx-target={@target} class="w-28 shrink-0">
      <input type="hidden" name={@form[:part].name} value={@form[:part].value} />
      <input
        id={"#{@id}-slider"}
        type="range"
        name={@form[:volume_percent].name}
        min="0"
        max="100"
        value={@volume_percent}
        title={"#{@part.name}: #{@volume_percent}%"}
        aria-label={"#{@part.name} volume"}
        phx-debounce="50"
        class="range range-xs w-full"
      />
    </.form>
    """
  end

  @impl true
  @spec handle_event(String.t(), map(), Phoenix.LiveView.Socket.t()) ::
          {:noreply, Phoenix.LiveView.Socket.t()}
  def handle_event("set_volume", %{"mix" => %{"part" => id, "volume_percent" => volume}}, socket)
      when is_binary(volume) do
    with {percent, ""} <- Integer.parse(volume) do
      change(socket, id, &%{&1 | volume_percent: percent |> max(0) |> min(100)})
    end

    {:noreply, socket}
  end

  def handle_event("toggle_mute", %{"part" => id}, socket) do
    change(socket, id, &%{&1 | muted?: not &1.muted?})
    {:noreply, socket}
  end

  def handle_event("toggle_solo", %{"part" => id}, socket) do
    change(socket, id, &%{&1 | solo?: not &1.solo?})
    {:noreply, socket}
  end

  def handle_event(_event, _params, socket), do: {:noreply, socket}

  @impl true
  @spec render(map()) :: Phoenix.LiveView.Rendered.t()
  def render(assigns) do
    ~H"""
    <div id={@id}>
      <Dropdown.dropdown id={"#{@id}-dropdown"}>
        <:summary
          id={"#{@id}-button"}
          title="Mute, solo or turn down each part, while you listen"
          class="btn btn-sm gap-1.5 border-base-300"
        >
          <.icon name="hero-adjustments-horizontal" class="size-4" /> Mixer
        </:summary>
        <div class="dropdown-content z-30 mt-1 w-80 space-y-2 rounded-box border border-base-300 bg-base-100 p-3 shadow-lg">
          <p class="text-xs opacity-70">For listening only; nothing is saved.</p>
          <ul id={"#{@id}-parts"} class="space-y-1.5">
            <.part_row
              :for={part <- @parts}
              id={"#{@id}-part-#{part.id}"}
              part={part}
              part_mix={Mix.part(@mix, part.id)}
              target={@myself}
            />
          </ul>
        </div>
      </Dropdown.dropdown>
    </div>
    """
  end

  # Reports the mix with part `id` (one of `:parts`) changed by `fun`.
  defp change(socket, id, fun) do
    %{parts: parts, mix: mix} = socket.assigns

    if Enum.any?(parts, &(&1.id == id)) do
      Intent.notify({:mix, Mix.put(mix, id, fun.(Mix.part(mix, id)))})
    end
  end
end
