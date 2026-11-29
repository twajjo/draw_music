defmodule DrawMusicWeb.Editor.RestoredNotice do
  @moduledoc """
  The notice the editor shows when it brought back unsaved work from
  before a reload (`DrawMusicWeb.EditorLive.KeepDraft`): it says so, and
  offers to discard that work and start again from the saved version, or
  from a new piece on the main page. Dismissing it keeps the work and
  hides the notice.

  ## Inputs
    * `:id`: the notice's id.
    * `:saved?`: whether the page is a saved version (else the main page's
      new piece), for the words.

  ## Messages to the parent
  Through `DrawMusicWeb.Editor.Intent`:
    * `:discard_draft`: after the user confirms, the kept work is dropped
      and the page opened afresh.
  """

  use DrawMusicWeb, :live_component

  alias DrawMusicWeb.Editor.Intent

  @impl true
  @spec handle_event(String.t(), map(), Phoenix.LiveView.Socket.t()) ::
          {:noreply, Phoenix.LiveView.Socket.t()}
  def handle_event("discard", _params, socket) do
    Intent.notify(:discard_draft)
    {:noreply, socket}
  end

  def handle_event("dismiss", _params, socket), do: {:noreply, assign(socket, :dismissed?, true)}

  @impl true
  @spec mount(Phoenix.LiveView.Socket.t()) :: {:ok, Phoenix.LiveView.Socket.t()}
  def mount(socket), do: {:ok, assign(socket, :dismissed?, false)}

  @impl true
  @spec render(map()) :: Phoenix.LiveView.Rendered.t()
  def render(assigns) do
    ~H"""
    <div id={@id} role="status">
      <div
        :if={!@dismissed?}
        class="mt-3 flex flex-wrap items-center gap-3 rounded-box border border-info/40 bg-info/10 px-4 py-2 text-sm"
      >
        <.icon name="hero-arrow-path" class="size-4 shrink-0 text-info" />
        <span class="grow">Your unsaved changes from before the reload are back.</span>
        <button
          id={"#{@id}-discard"}
          type="button"
          phx-click="discard"
          phx-target={@myself}
          data-confirm={discard_question(@saved?)}
          class="btn btn-ghost btn-xs"
        >
          {discard_label(@saved?)}
        </button>
        <button
          id={"#{@id}-dismiss"}
          type="button"
          title="Keep them and hide this"
          aria-label="Keep them and hide this"
          phx-click="dismiss"
          phx-target={@myself}
          class="btn btn-ghost btn-xs btn-square"
        >
          <.icon name="hero-x-mark" class="size-4" />
        </button>
      </div>
    </div>
    """
  end

  defp discard_label(true = _saved?), do: "Discard them"
  defp discard_label(_new), do: "Discard and start a new piece"

  defp discard_question(true = _saved?) do
    "Discard the unsaved changes and go back to the saved version?"
  end

  defp discard_question(_new), do: "Discard this unsaved piece and start a new one?"
end
