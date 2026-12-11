defmodule DrawMusicWeb.EditorLive.Versions do
  @moduledoc """
  What changes the version beside its notes, and saving it: a
  `:handle_info` hook on `DrawMusicWeb.EditorLive` (`attach/1`) taking the
  components' intents (`DrawMusicWeb.Editor.Intent`)

    * `{:settings, key, fields}`: Score settings apply at once; a new key
      waits for the transpose dialog;
    * `{:transpose, key, direction}` and `{:rekey, key}`: the score in
      another key (on a saved version, stored as a new version in it);
    * `{:instrument, program}`: the playback instrument made the version's
      (a score of one grand part is re-instrumented, until PR 10f);
    * `{:parts, parts}`: the parts dialog's Apply;
    * `{:saved, version, message}`: stored; a new version or composition
      opens.

  Play mode doesn't change the settings or the key. Other messages go on
  to the LiveView.
  """

  import DrawMusicWeb.LibraryComponents, only: [version_path: 3]
  import Phoenix.Component, only: [assign: 2, assign: 3]
  import Phoenix.LiveView, only: [attach_hook: 4, push_navigate: 2, put_flash: 3]

  alias DrawMusic.Library
  alias DrawMusic.Library.{Key, Version}
  alias DrawMusic.Music.{Context, Editing, Part, Rekey, Session, Transpose}
  alias DrawMusicWeb.Editor.Messages
  alias DrawMusicWeb.EditorLive.{Edit, KeepDraft}
  alias DrawMusicWeb.EditorSupport.{Saving, Settings}
  alias Phoenix.LiveView.Socket

  @own_instruments "Each part has its own instrument: set them in Parts"

  @doc "Attaches the hook."
  @spec attach(Socket.t()) :: Socket.t()
  def attach(%Socket{} = socket), do: attach_hook(socket, :versions, :handle_info, &info/2)

  defp apply_settings(socket, key, fields) do
    case Settings.apply(socket.assigns.session, fields) do
      {:ok, session} ->
        %{extras: old} = socket.assigns

        socket
        |> assign(
          session: touched(session, fields.tempo_text, old.tempo_text),
          dialog: transpose_prompt(key, session.ctx),
          extras: %{old | tempo_text: fields.tempo_text}
        )
        |> Edit.assign_layout()
        |> choose_instrument(fields.instrument)

      {:error, reason} ->
        put_flash(socket, :error, Messages.refused(reason))
    end
  end

  # The score with `parts` (`Editing.apply_parts/3`), undoably; the version
  # plays on the first part's instrument (`Score.instrument/1`). A refusal
  # is flashed.
  defp change_parts(socket, parts) do
    case Edit.apply_edit(socket, &Editing.apply_parts(&1, &2, parts)) do
      {:ok, socket, _extra} ->
        {:ok, socket}

      {:error, socket} ->
        {:error, socket}
    end
  end

  # Until the parts dialog is the one place instruments are set (PR 10f),
  # one chosen in Score settings or the transport re-instruments a score
  # of one grand part, as a parts change; a score of other parts keeps
  # its instruments, and says where they are set.
  defp choose_instrument(socket, program) do
    case socket.assigns.session.score.parts do
      [%Part{instrument: ^program} | _others] ->
        socket

      [%Part{layout: :grand} = part] ->
        {_outcome, socket} = change_parts(socket, [%{Part.grand(program) | id: part.id}])
        socket

      _other_parts ->
        put_flash(socket, :info, @own_instruments)
    end
  end

  # A key change on a saved version is stored as a new version in that key;
  # on the draft it just applies.
  defp in_new_key(%{assigns: %{version: %Version{id: nil}}} = socket, _sf, _mode) do
    Edit.assign_layout(socket)
  end

  defp in_new_key(socket, sf, mode) do
    %{current_scope: scope, composition: composition, version: old} = socket.assigns
    attrs = Settings.version_attrs(socket.assigns.session, socket.assigns.extras)

    # The same parts in the new key.
    case Library.save_in_arrangement(
           scope,
           composition,
           %{sf: sf, mode: mode},
           attrs.score.parts,
           attrs
         ) do
      {:ok, saved} ->
        message =
          "Saved as #{Key.name(sf, mode)} v#{saved.number} " <>
            "(#{Key.name(old.key)} v#{old.number} is kept)"

        saved_and_open(socket, saved, message)

      {:error, changeset} ->
        put_flash(socket, :error, Saving.error_message(changeset))
    end
  end

  # Play mode doesn't change the score's settings or its key.
  defp info({:editor, {intent, _key, _value}}, %{assigns: %{editor_mode: :play}} = socket)
       when intent in [:settings, :transpose] do
    {:halt, socket}
  end

  # Settings apply at once; a new key is confirmed in the transpose dialog.
  defp info({:editor, {:settings, key, fields}}, socket) do
    {:halt, apply_settings(socket, key, fields)}
  end

  # Suggest key: the same sounds in the chosen key, saved in it as a new key
  # change would be.
  defp info({:editor, {:rekey, {sf, mode}}}, socket) do
    %{session: session} = socket.assigns
    score = Rekey.to_signature(session.score, sf)
    session = Session.change_context(session, %{session.ctx | sf: sf, mode: mode}, score)

    {:halt,
     socket
     |> assign(:session, session)
     |> in_new_key(sf, mode)}
  end

  defp info({:editor, {:transpose, {sf, mode}, direction}}, socket) do
    %{session: session} = socket.assigns
    from = {session.ctx.sf, session.ctx.mode}
    socket = assign(socket, :dialog, nil)

    case Transpose.to_key(session.score, from, {sf, mode}, direction) do
      {:ok, score} ->
        session = Session.change_context(session, %{session.ctx | sf: sf, mode: mode}, score)

        {:halt,
         socket
         |> assign(:session, session)
         |> in_new_key(sf, mode)}

      {:error, reason} ->
        {:halt, put_flash(socket, :error, Messages.refused(reason))}
    end
  end

  # The playback instrument, made the version's: unsaved work until saved.
  defp info({:editor, {:instrument, program}}, socket) do
    {:halt, choose_instrument(socket, program)}
  end

  # Play mode doesn't change the parts.
  defp info({:editor, {:parts, _parts}}, %{assigns: %{editor_mode: :play}} = socket) do
    {:halt, socket}
  end

  # The parts dialog's Apply: it closes once the parts are the score's;
  # refused, it stays open with the reason flashed.
  defp info({:editor, {:parts, parts}}, socket) do
    case change_parts(socket, parts) do
      {:ok, socket} -> {:halt, assign(socket, :dialog, nil)}
      {:error, socket} -> {:halt, socket}
    end
  end

  # The version being edited was stored: carry on with it.
  defp info(
         {:editor, {:saved, %Version{id: id} = saved, message}},
         %{assigns: %{version: %Version{id: id}}} = socket
       ) do
    {:halt,
     socket
     |> assign(
       version: saved,
       session: Session.saved(socket.assigns.session),
       restored_draft?: false
     )
     |> put_flash(:info, message)}
  end

  # A new version or composition: open it.
  defp info({:editor, {:saved, saved, message}}, socket) do
    {:halt, saved_and_open(socket, saved, message)}
  end

  defp info(_message, socket), do: {:cont, socket}

  # The page is left before it renders again, so its draft goes now.
  defp saved_and_open(socket, saved, message) do
    socket
    |> assign(:session, Session.saved(socket.assigns.session))
    |> KeepDraft.forget()
    |> put_flash(:info, message)
    |> push_navigate(to: version_path(saved.key.composition.id, saved.key, saved))
  end

  # The marking and instrument live beside the session; changing them is
  # still unsaved work.
  defp touched(session, same, same), do: session
  defp touched(session, _new, _old), do: %{session | dirty?: true}

  # A key other than the current one waits for the transpose dialog; the
  # same key closes the settings with nothing more to ask.
  defp transpose_prompt({sf, mode}, %Context{sf: sf, mode: mode}), do: nil
  defp transpose_prompt(key, _ctx), do: {:transpose, key}
end
