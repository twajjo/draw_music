defmodule DrawMusicWeb.Editor.PartsDialog do
  @moduledoc """
  The score's parts, top to bottom: each one's name, short name,
  instrument and staff; add, remove and reorder them, then Apply.

  A standalone LiveComponent: it keeps the working list to itself
  (`DrawMusicWeb.EditorSupport.PartsDraft`) and gives the editor the parts
  on Apply. The editor applies them to the score
  (`DrawMusic.Music.Editing.apply_parts/3`), undoably, and keeps the
  dialog open if they are refused.

  ## Inputs
    * `:id`: the component's id (required by LiveView).
    * `:parts`: the score's `DrawMusic.Music.Part`s, in order (required).
    * `:sounding`: the ids of the parts that have notes; removing one of
      them asks first (default none).

  ## Intents
    * `{:parts, parts}`: Apply, with the parts as they should be.
    * `:close`: Cancel, Esc or a click outside; nothing changed.
  """

  use DrawMusicWeb, :live_component

  import DrawMusicWeb.LibraryComponents, only: [instrument_options: 0]
  import DrawMusicWeb.PartsDialog.PartRow

  alias DrawMusic.Music.Editing.Parts
  alias DrawMusicWeb.Editor.Intent
  alias DrawMusicWeb.EditorSupport.PartsDraft

  @directions %{"up" => :up, "down" => :down}

  @impl true
  @spec handle_event(String.t(), map(), Phoenix.LiveView.Socket.t()) ::
          {:noreply, Phoenix.LiveView.Socket.t()}
  def handle_event("add", _params, socket) do
    {:noreply, update(socket, :draft, &PartsDraft.add/1)}
  end

  def handle_event("apply", _params, socket) do
    Intent.notify({:parts, socket.assigns.draft.parts})
    {:noreply, socket}
  end

  def handle_event("change", params, socket) do
    draft = PartsDraft.change(socket.assigns.draft, params["parts"] || %{}, params["_target"])
    {:noreply, assign(socket, :draft, draft)}
  end

  def handle_event("close", _params, socket) do
    Intent.notify(:close)
    {:noreply, socket}
  end

  def handle_event("confirm_remove", _params, socket) do
    {:noreply, update(socket, :draft, &PartsDraft.confirm_remove/1)}
  end

  def handle_event("keep", _params, socket) do
    {:noreply, update(socket, :draft, &PartsDraft.keep/1)}
  end

  def handle_event("move", %{"id" => id, "direction" => direction}, socket) do
    case Map.fetch(@directions, direction) do
      {:ok, direction} -> {:noreply, update(socket, :draft, &PartsDraft.move(&1, id, direction))}
      :error -> {:noreply, socket}
    end
  end

  def handle_event("move", _no_part, socket), do: {:noreply, socket}

  def handle_event("remove", %{"id" => id}, socket) do
    {:noreply, update(socket, :draft, &PartsDraft.remove(&1, id))}
  end

  def handle_event("remove", _no_part, socket), do: {:noreply, socket}

  @impl true
  @spec render(map()) :: Phoenix.LiveView.Rendered.t()
  def render(assigns) do
    ~H"""
    <div class="fixed inset-0 z-50 grid place-items-center bg-black/40 p-4">
      <div
        id="parts-dialog"
        role="dialog"
        aria-modal="true"
        aria-label="Parts"
        class="max-h-full w-full max-w-5xl overflow-y-auto rounded-box border border-base-300 bg-base-100 p-6 shadow-2xl"
        phx-click-away="close"
        phx-window-keydown="close"
        phx-key="Escape"
        phx-target={@myself}
      >
        <.heading />
        <.form for={@form} id="parts-form" phx-change="change" phx-submit="apply" phx-target={@myself}>
          <ol class="mt-4 space-y-2">
            <.part_row
              :for={{part, index} <- Enum.with_index(@draft.parts)}
              part={part}
              first?={index == 0}
              last?={index == length(@draft.parts) - 1}
              only?={length(@draft.parts) == 1}
              removing?={@draft.removing == part.id}
              instrument_options={@instrument_options}
              layout_options={@layout_options}
              target={@myself}
            />
          </ol>
          <.footer full?={length(@draft.parts) >= @max_parts} target={@myself} />
        </.form>
      </div>
    </div>
    """
  end

  # The working list starts from the score's parts once; later updates
  # from the editor leave what is being changed alone.
  @impl true
  @spec update(map(), Phoenix.LiveView.Socket.t()) :: {:ok, Phoenix.LiveView.Socket.t()}
  def update(%{parts: [_first | _others] = parts} = assigns, socket) do
    sounding = Map.get(assigns, :sounding, MapSet.new())

    {:ok,
     socket
     |> assign(:id, assigns.id)
     |> assign_new(:draft, fn -> PartsDraft.new(parts, sounding) end)
     |> assign_new(:form, fn -> to_form(%{}, as: :parts) end)
     |> assign_new(:instrument_options, &instrument_options/0)
     |> assign_new(:layout_options, &PartsDraft.layout_options/0)
     |> assign(:max_parts, Parts.max_parts())}
  end

  def update(_assigns, _socket), do: raise(ArgumentError, "PartsDialog needs its :parts")

  attr :full?, :boolean, required: true, doc: "whether the score has as many parts as it can"
  attr :target, :any, required: true

  # Add on the left; Cancel and Apply on the right.
  defp footer(assigns) do
    ~H"""
    <div class="mt-4 flex items-center gap-2">
      <button
        id="parts-add"
        type="button"
        phx-click="add"
        phx-target={@target}
        disabled={@full?}
        class="btn btn-ghost"
      >
        <.icon name="hero-plus-micro" class="size-4" /> Add a part
      </button>
      <button
        id="parts-cancel"
        type="button"
        phx-click="close"
        phx-target={@target}
        class="btn btn-ghost ml-auto"
      >
        Cancel
      </button>
      <button id="parts-apply" type="submit" class="btn btn-primary">Apply</button>
    </div>
    """
  end

  # The title, and what a change of parts means for saving.
  defp heading(assigns) do
    ~H"""
    <h2 class="text-lg font-semibold">Parts</h2>
    <p class="mt-1 text-sm opacity-70">
      Top to bottom, as the score shows them. New instruments or staves are saved as a new version.
    </p>
    """
  end
end
