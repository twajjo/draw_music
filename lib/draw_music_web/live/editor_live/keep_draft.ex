defmodule DrawMusicWeb.EditorLive.KeepDraft do
  @moduledoc """
  Keeps `DrawMusicWeb.EditorLive`'s unsaved work across a reload, in
  `DrawMusic.Drafts` (see `plans/draft-store.md`).

    * `resume/1`, on mount: a draft kept for this user and page takes the
      place of what was opened, and `:restored_draft?` says so (the editor
      shows `DrawMusicWeb.Editor.RestoredNotice`).
    * `attach/1`: after every render, the draft is kept while there is
      unsaved work, and removed once it is saved. Every change reaches the
      page through a render, so no edit, setting or dialog needs to
      remember to keep it.
    * `forget/1`: removes it at once, for a save that leaves the page
      before it renders again (a new version or composition opens).
    * `discard/1`: removes it and keeps no more, as the page is left with
      its unsaved work thrown away.

  Unsaved work is a dirty session, or, on the main page's new piece,
  details given before the first save.
  """

  import Phoenix.Component, only: [assign: 2, assign: 3]
  import Phoenix.LiveView, only: [attach_hook: 4, put_private: 3]

  alias DrawMusic.Drafts
  alias DrawMusic.Library.{Composition, Version}
  alias DrawMusicWeb.EditorSupport.{Draft, Saving}
  alias Phoenix.LiveView.Socket

  @doc "Attaches the hook."
  @spec attach(Socket.t()) :: Socket.t()
  def attach(%Socket{} = socket), do: attach_hook(socket, :keep_draft, :after_render, &keep/1)

  @doc """
  Throws this page's unsaved work away: its draft is removed and no other
  is kept, though the page may render once more before it is left.
  """
  @spec discard(Socket.t()) :: Socket.t()
  def discard(%Socket{} = socket) do
    socket
    |> forget()
    |> put_private(:keep_draft?, false)
  end

  @doc "Removes this page's draft now."
  @spec forget(Socket.t()) :: Socket.t()
  def forget(%Socket{} = socket) do
    Drafts.delete(key(socket))
    put_private(socket, :kept_draft, nil)
  end

  @doc """
  Takes up the draft kept for this user and page, if there is one: its
  session and extras, and on the main page its composition (a saved
  version's composition is read afresh, as its details are saved at once).
  """
  @spec resume(Socket.t()) :: Socket.t()
  def resume(%Socket{} = socket) do
    case Drafts.fetch(key(socket)) do
      {:ok, %Draft{} = draft} ->
        socket
        |> assign(session: draft.session, extras: draft.extras)
        |> resume_composition(draft.composition)
        |> assign(:restored_draft?, true)
        |> put_private(:kept_draft, draft)

      _none ->
        assign(socket, :restored_draft?, false)
    end
  end

  defp draft(%{session: session, extras: extras, composition: composition}) do
    %Draft{session: session, extras: extras, composition: composition}
  end

  # Writes only when the draft changed since it was last kept: most
  # renders (a hover, a menu) leave it as it was.
  defp keep(%Socket{private: %{keep_draft?: false}} = socket), do: socket

  defp keep(%Socket{} = socket) do
    draft = draft(socket.assigns)

    case {unsaved?(socket.assigns), socket.private[:kept_draft]} do
      {true, ^draft} ->
        socket

      {true, _older} ->
        Drafts.put(key(socket), draft)
        put_private(socket, :kept_draft, draft)

      {false, nil} ->
        socket

      {false, _kept} ->
        forget(socket)
    end
  end

  defp key(%Socket{assigns: %{current_scope: scope, version: version}}) do
    Draft.key(scope.user.id, version)
  end

  defp resume_composition(%{assigns: %{version: %Version{id: nil}}} = socket, composition) do
    assign(socket, composition: composition, page_title: composition.name)
  end

  defp resume_composition(socket, _composition), do: socket

  # A new piece's details count as work before its first save.
  defp unsaved?(%{session: %{dirty?: true}}), do: true

  defp unsaved?(%{version: %Version{id: nil}, composition: %Composition{} = composition}) do
    composition != Saving.blank_composition()
  end

  defp unsaved?(_assigns), do: false
end
