defmodule DrawMusicWeb.Editor.Mixer do
  @moduledoc """
  The **Mixer** (Play mode): how each part is heard while the editor is
  open, for listening only. A button opens a popover with one row per part,
  in score order: **M** mutes it, **S** solos it, a slider sets its volume,
  and **Hear as** plays it on another instrument. The **All parts** row on
  top sets every part's Hear as, and shows "Mixed" when they differ; the
  "Hear all parts as" picker beside the button is the same setting,
  always in view, so the two always agree. Nothing is saved, and exports
  ignore it (see `plans/part-mixer-design.md`).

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
  alias DrawMusicWeb.LibraryComponents
  alias DrawMusicWeb.Score.{Mix, PartMix}

  # The All parts row's form names it with this in place of a part's id.
  @all_parts "all"

  @doc "The All parts row: a Hear as menu that sets every part's."
  attr :id, :string, required: true
  attr :hear_as, :any, required: true, doc: "a GM program, nil (each its own) or `:mixed`"
  attr :instrument_options, :list, required: true
  attr :target, :any, required: true

  @spec all_parts_row(map()) :: Phoenix.LiveView.Rendered.t()
  def all_parts_row(assigns) do
    ~H"""
    <div class="flex items-center gap-2 border-b border-base-300 pb-2">
      <span class="w-20 shrink-0 text-sm font-semibold">All parts</span>
      <.hear_as_menu
        id={@id}
        part_id={all_parts()}
        label="Hear all parts as"
        hear_as={@hear_as}
        own="Each part's own"
        instrument_options={@instrument_options}
        target={@target}
      />
    </div>
    """
  end

  @doc """
  A Hear as menu: `own` (the part's own instrument), "Mixed" only while
  the parts differ, or an instrument.
  """
  attr :id, :string, required: true
  attr :part_id, :string, required: true, doc: "the part's id, or the All parts row's"
  attr :label, :string, required: true
  attr :hear_as, :any, required: true, doc: "a GM program, nil (its own) or `:mixed`"
  attr :own, :string, required: true, doc: "what the own-instrument choice says"
  attr :instrument_options, :list, required: true
  attr :target, :any, required: true
  attr :class, :string, default: "min-w-0 grow", doc: "the form's size in its row"
  attr :select_class, :string, default: "select select-xs w-full", doc: "the select's size"

  @spec hear_as_menu(map()) :: Phoenix.LiveView.Rendered.t()
  def hear_as_menu(assigns) do
    assigns =
      assign(assigns,
        form:
          to_form(%{"part" => assigns.part_id, "hear_as" => menu_value(assigns.hear_as)},
            as: :mix
          ),
        options:
          [{assigns.own, "own"} | mixed_option(assigns.hear_as)] ++ assigns.instrument_options
      )

    ~H"""
    <.form
      for={@form}
      id={@id}
      phx-change="set_hear_as"
      phx-target={@target}
      class={[@class, "[&_.fieldset]:m-0 [&_.fieldset]:p-0"]}
    >
      <input type="hidden" name={@form[:part].name} value={@form[:part].value} />
      <.input
        field={@form[:hear_as]}
        id={"#{@id}-select"}
        type="select"
        options={@options}
        aria-label={@label}
        title={@label}
        class={@select_class}
      />
    </.form>
    """
  end

  @doc "A part's row: its name, M, S and the volume slider, then its Hear as menu."
  attr :id, :string, required: true
  attr :part, :any, required: true, doc: "the part (`DrawMusic.Music.Part`)"
  attr :part_mix, PartMix, required: true
  attr :instrument_options, :list, required: true
  attr :target, :any, required: true

  @spec part_row(map()) :: Phoenix.LiveView.Rendered.t()
  def part_row(assigns) do
    ~H"""
    <li id={@id} class="space-y-1">
      <div class="flex items-center gap-2">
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
      </div>
      <.hear_as_menu
        id={"#{@id}-hear-as"}
        part_id={@part.id}
        label={"Hear #{@part.name} as"}
        hear_as={@part_mix.hear_as}
        own="Its own"
        instrument_options={@instrument_options}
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

  def handle_event("set_hear_as", %{"mix" => %{"part" => id, "hear_as" => value}}, socket) do
    with {:ok, hear_as} <- parse_hear_as(value) do
      hear_as(socket, id, hear_as)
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
  @spec mount(Phoenix.LiveView.Socket.t()) :: {:ok, Phoenix.LiveView.Socket.t()}
  def mount(socket) do
    {:ok, assign(socket, :instrument_options, LibraryComponents.instrument_options())}
  end

  @impl true
  @spec render(map()) :: Phoenix.LiveView.Rendered.t()
  def render(assigns) do
    ~H"""
    <div id={@id} class="flex min-w-0 items-center gap-2">
      <%!-- All parts, always in view. It gives way first when the row is
           short of room, so the row never runs past the palette's edge. --%>
      <.hear_as_menu
        id={"#{@id}-hear-as-picker"}
        part_id={all_parts()}
        label="Hear all parts as"
        hear_as={Mix.hear_as(@mix, @parts)}
        own="Each part's own"
        instrument_options={@instrument_options}
        target={@myself}
        class="w-52 min-w-28 shrink"
        select_class="select select-sm w-full"
      />
      <Dropdown.dropdown id={"#{@id}-dropdown"}>
        <:summary
          id={"#{@id}-button"}
          title="Mute, solo, turn down or re-voice each part, while you listen"
          class="btn btn-sm gap-1.5 border-base-300"
        >
          <.icon name="hero-adjustments-horizontal" class="size-4" /> Mixer
        </:summary>
        <div class="dropdown-content z-30 mt-1 w-96 space-y-2 rounded-box border border-base-300 bg-base-100 p-3 shadow-lg">
          <p class="text-xs opacity-70">For listening only; nothing is saved.</p>
          <.all_parts_row
            id={"#{@id}-all-hear-as"}
            hear_as={Mix.hear_as(@mix, @parts)}
            instrument_options={@instrument_options}
            target={@myself}
          />
          <ul id={"#{@id}-parts"} class="space-y-2.5">
            <.part_row
              :for={part <- @parts}
              id={"#{@id}-part-#{part.id}"}
              part={part}
              part_mix={Mix.part(@mix, part.id)}
              instrument_options={@instrument_options}
              target={@myself}
            />
          </ul>
        </div>
      </Dropdown.dropdown>
    </div>
    """
  end

  defp all_parts, do: @all_parts

  # Reports the mix with part `id` (one of `:parts`) changed by `fun`.
  defp change(socket, id, fun) do
    %{parts: parts, mix: mix} = socket.assigns

    if Enum.any?(parts, &(&1.id == id)) do
      Intent.notify({:mix, Mix.put(mix, id, fun.(Mix.part(mix, id)))})
    end
  end

  # The All parts row sets every part; a part's row, that part.
  defp hear_as(socket, @all_parts, hear_as) do
    %{parts: parts, mix: mix} = socket.assigns
    Intent.notify({:mix, Mix.hear_all_as(mix, parts, hear_as)})
  end

  # A part heard as its own instrument, picked by name, is Its own.
  defp hear_as(socket, id, hear_as) do
    own = Enum.find_value(socket.assigns.parts, &(&1.id == id && &1.instrument))
    change(socket, id, &%{&1 | hear_as: if(hear_as == own, do: nil, else: hear_as)})
  end

  defp menu_value(nil), do: "own"
  defp menu_value(:mixed), do: "mixed"
  defp menu_value(program), do: program

  # "Mixed" is shown, not chosen: it is there only while the parts differ.
  defp mixed_option(:mixed), do: [[key: "Mixed", value: "mixed", disabled: true]]
  defp mixed_option(_hear_as), do: []

  # "own": the part's own instrument; a GM program: that one. Names are
  # only matched, never made atoms.
  defp parse_hear_as("own"), do: {:ok, nil}

  defp parse_hear_as(value) when is_binary(value) do
    case Integer.parse(value) do
      {program, ""} when program in 0..127 -> {:ok, program}
      _invalid -> :error
    end
  end

  defp parse_hear_as(_value), do: :error
end
