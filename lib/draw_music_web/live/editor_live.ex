defmodule DrawMusicWeb.EditorLive do
  @moduledoc """
  The score editor, in the user's preferred layout (one long staff or
  page-style systems) to start with; the palette switches it for the
  session (`DrawMusicWeb.Editor.View`). `:show` opens a saved version;
  `:new` (the main page) starts a blank, unsaved composition
  (`DrawMusicWeb.EditorSupport.VersionLookup.open/3`). The score is drawn by
  `DrawMusicWeb.Editor.Drawing`; a refused edit's message comes from
  `DrawMusicWeb.Editor.Messages`.

  The score lives in a `DrawMusic.Music.Session` (selection, clipboard,
  undo/redo, unsaved changes); the palette state (armed item, note/rest
  row, Insert mode) is kept beside it. Every edit goes through
  `DrawMusicWeb.EditorLive.Edit`; the edits themselves are built by
  `DrawMusicWeb.EditorSupport.Commands` and `DrawMusicWeb.EditorSupport.Placing`.

  The components report their results as messages. This module takes the
  editing ones; two `:handle_info` hooks take the rest first:
  `DrawMusicWeb.EditorLive.ViewChanges` (Page / Strip, Sheet, the
  Preferences form) and `DrawMusicWeb.EditorLive.Versions` (Score
  settings, the key, the parts, saving).
  """

  use DrawMusicWeb, :live_view

  import DrawMusicWeb.{EditorComponents, EditorPage}
  import DrawMusicWeb.PreferencesComponents, only: [preferences_panel: 1]

  alias DrawMusic.Accounts
  alias DrawMusic.Music.{Context, Recording, Session}

  alias DrawMusicWeb.{DetailsDialog, LayoutToggle, PaperToggle}
  alias DrawMusicWeb.EditorSupport.{Arming, KeyEntry, KeysPlayed, Settings, Take, VersionLookup}

  alias DrawMusicWeb.Help.Shortcuts

  alias DrawMusicWeb.Editor.{
    MidiMenu,
    MidiRecorder,
    Palette,
    PaletteState,
    RestoredNotice,
    SaveMenu,
    ScoreCanvas,
    Transport,
    VersionExtras,
    View
  }

  alias DrawMusicWeb.EditorLive.{Edit, KeepDraft, Versions, ViewChanges}
  alias DrawMusicWeb.Score.Mix

  @impl true
  def handle_event("edit_details", _params, socket) do
    {:noreply, assign(socket, :dialog, :details)}
  end

  # Events from the browser that don't fit the current state (a menu action
  # with no menu open, malformed params) are ignored rather than crashing
  # the editor. Keep this clause last.
  def handle_event(_event, _params, socket), do: {:noreply, socket}

  @impl true
  def handle_info(:lay_out, socket), do: {:noreply, Edit.assign_layout(socket)}

  # The details dialog's results (see `DrawMusicWeb.DetailsDialog`).
  def handle_info({DetailsDialog, {:saved, composition}}, socket) do
    {:noreply,
     socket
     |> assign(composition: composition, page_title: composition.name, dialog: nil)
     |> put_flash(:info, "Details saved.")}
  end

  def handle_info({DetailsDialog, :closed}, socket), do: {:noreply, assign(socket, :dialog, nil)}

  # The editor components' results (see `DrawMusicWeb.Editor.Intent`); the
  # settings, key, parts and saving ones go to `EditorLive.Versions`.
  # Play mode doesn't edit the score, step through its history or arm the
  # palette.
  def handle_info({:editor, intent}, %{assigns: %{editor_mode: :play}} = socket)
      when is_tuple(intent) and elem(intent, 0) in [:edit, :history, :keys, :palette, :take] do
    {:noreply, socket}
  end

  def handle_info({:editor, :close}, socket), do: {:noreply, assign(socket, :dialog, nil)}

  def handle_info({:editor, {:edit, fun}}, socket), do: {:noreply, Edit.edit(socket, fun)}

  def handle_info({:editor, {:session, fun}}, socket) do
    {:noreply, update(socket, :session, fun)}
  end

  def handle_info({:editor, {:edit, fun, :follow}}, socket) do
    {:noreply, Edit.edit_and_follow(socket, fun)}
  end

  def handle_info({:editor, {:edit, fun, :select}}, socket) do
    {:noreply, Edit.edit_and_select(socket, fun)}
  end

  # The restored work is thrown away, and the page opens as the address
  # gives it: the saved version, or a new piece.
  def handle_info({:editor, :discard_draft}, socket) do
    {:noreply,
     socket
     |> KeepDraft.discard()
     |> push_navigate(to: socket.assigns.path)}
  end

  def handle_info({:editor, {:flash, kind, message}}, socket) do
    {:noreply, put_flash(socket, kind, message)}
  end

  def handle_info({:editor, {:open, dialog}}, socket),
    do: {:noreply, assign(socket, :dialog, dialog)}

  def handle_info({:editor, {:palette, changes}}, socket) do
    {:noreply, update(socket, :palette, &PaletteState.change(&1, changes))}
  end

  # (Leaving Play mode stops playback: `Editor.Transport` sees the mode.) A
  # range selected for playback shouldn't become an edit target, so entering
  # Edit narrows the selection to its first event; entering Play keeps it.
  # Keys played while a take records belong to the take, not to step entry.
  def handle_info(
        {:editor, {:keys, %KeysPlayed{}}},
        %{assigns: %{palette: %{recording?: true}}} = socket
      ) do
    {:noreply, socket}
  end

  # Keys played on a MIDI keyboard: one edit at the cursor (else the
  # start), as long as the palette's length rule says; the cursor follows.
  # The part they go into is pinned as the menu's choice, so a default
  # never moves under the player when parts are added later.
  def handle_info({:editor, {:keys, %KeysPlayed{} = keys}}, socket) do
    %{palette: palette, session: session} = socket.assigns
    length = KeyEntry.entry_length(palette.midi_length, palette.armed, keys.held_ms)
    part = KeyEntry.entry_part(session.score.parts, palette.midi_part_id)

    edit =
      KeyEntry.edit(
        keys.midis,
        length,
        palette.row_kind,
        session.cursor || 0,
        palette.insert?,
        part
      )

    {:noreply,
     socket
     |> update(:palette, &PaletteState.change(&1, %{midi_part_id: part && part.id}))
     |> Edit.edit_and_follow(edit)}
  end

  # A take recorded in time (`DrawMusic.Music.Recording`), into the part
  # keys go into, pinned as for keys; one edit, the cursor after it. Keys
  # outside the part's range were left out: the flash says how many.
  def handle_info({:editor, {:take, %Take{} = take}}, socket) do
    %{palette: palette, session: session} = socket.assigns
    part = KeyEntry.entry_part(session.score.parts, palette.midi_part_id)

    recording = %Recording{
      from_tick: take.from_tick,
      notes: take.notes,
      part: part,
      grid_ticks: Recording.grid_ticks(palette.record_grid)
    }

    edit = fn score, ctx ->
      Recording.record(score, ctx, recording)
    end

    {:noreply,
     socket
     |> update(:palette, &PaletteState.change(&1, %{midi_part_id: part.id}))
     |> Edit.edit_and_follow(edit)
     |> left_out(Recording.outside(take.notes, part), part)}
  end

  def handle_info({:editor, {:mix, %Mix{} = mix}}, socket) do
    {:noreply, assign(socket, :mix, mix)}
  end

  def handle_info({:editor, {:mode, mode}}, socket) when mode in [:edit, :play] do
    {:noreply,
     socket
     |> assign(:editor_mode, mode)
     |> update(:palette, &PaletteState.change(&1, %{armed: nil, recording?: false}))
     |> close_menu()
     |> narrow_selection_for(mode)}
  end

  def handle_info({:editor, {:history, direction}}, socket) when direction in [:undo, :redo] do
    {:noreply,
     socket
     |> update(:session, &history_step(&1, direction))
     |> Edit.assign_layout()}
  end

  # The Preferences panel is part of the address (`?panel=preferences`), so
  # opening and closing it are patches: the editor, unsaved work included,
  # stays as it is. However it's closed (Save, Cancel, or the browser's Back),
  # the editor goes back to the stored preferences, dropping any preview.
  @impl true
  def handle_params(params, uri, socket) do
    open? = params["panel"] == "preferences"

    {:noreply,
     socket
     |> assign(:path, URI.parse(uri).path)
     |> closing_preferences(Map.get(socket.assigns, :preferences?, false), open?)
     |> assign(:preferences?, open?)}
  end

  @impl true
  def mount(params, _session, socket) do
    {composition, version, title} =
      VersionLookup.open(socket.assigns.live_action, socket.assigns.current_scope, params)

    {:ok,
     socket
     |> assign(:page_title, title)
     |> assign(:composition, composition)
     |> assign(:version, version)
     |> assign(:session, Session.new(version.score, Context.from_version(version)))
     |> assign(:palette, %PaletteState{midi_length: socket.assigns.current_scope.user.midi_length})
     # At most one dialog (or the right-click menu) is open at a time.
     |> assign(:dialog, nil)
     |> assign(:editor_mode, :edit)
     # The Mixer's settings: for listening only, while the editor is open.
     |> assign(:mix, Mix.new())
     |> assign(:extras, VersionExtras.from_version(version))
     |> assign(:view, View.from_user(socket.assigns.current_scope.user))
     # Unsaved work kept from before a reload takes the place of what the
     # address opened, and is kept from now on.
     |> KeepDraft.resume()
     |> KeepDraft.attach()
     |> Edit.assign_placeholder()
     |> lay_out_after_join()
     # Hooks taking some components' results before `handle_info/2`: the
     # view (Page / Strip, Sheet, the Preferences form), then the version
     # (settings, key, parts, saving).
     |> ViewChanges.attach()
     |> Versions.attach()}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app
      flash={@flash}
      current_scope={@current_scope}
      preferences_patch={"#{@path}?panel=preferences"}
      import_panel={@import_panel}
      paper={@view.paper}
      wide
    >
      <.editor_header
        composition={@composition}
        version={@version}
        parts={@session.score.parts}
      />
      <.live_component
        :if={@restored_draft?}
        module={RestoredNotice}
        id="restored-notice"
        saved?={@version.id != nil}
      />

      <.live_component
        module={Palette}
        id="editor-palette"
        armed={@palette.armed}
        row_kind={@palette.row_kind}
        insert?={@palette.insert?}
        beat={Arming.beat(@session.ctx)}
        selection={Session.selection_ids(@session)}
        can_undo?={@session.undo != []}
        can_redo?={@session.redo != []}
        mode={@session.ctx.mode}
        editor_mode={@editor_mode}
        key_suggestion={@drawing.key_suggestion}
      >
        <:play_controls>
          <.live_component
            module={Transport}
            id="transport"
            score={@session.score}
            ctx={@session.ctx}
            selection={@session.selection}
            engraved={@drawing.engraved}
            editor_mode={@editor_mode}
            lines?={@view.layout == :page}
            mix={@mix}
          />
        </:play_controls>
        <:below_mode>
          <.live_component
            module={LayoutToggle}
            id="score-layout"
            layout={@view.layout}
            button_class="h-auto"
          />
        </:below_mode>
        <:trailing>
          <.live_component
            module={SaveMenu}
            id="saving"
            scope={@current_scope}
            version={@version}
            version_attrs={Settings.version_attrs(@session, @extras)}
            dirty?={@session.dirty?}
          />
        </:trailing>
        <:below_trailing>
          <.live_component
            module={MidiMenu}
            id="midi-menu"
            editor_mode={@editor_mode}
            midi_length={@palette.midi_length}
            parts={@session.score.parts}
            midi_part={KeyEntry.entry_part(@session.score.parts, @palette.midi_part_id)}
            recording?={@palette.recording?}
            record_click?={@palette.record_click?}
            record_count_in={@palette.record_count_in}
            record_grid={@palette.record_grid}
          />
          <.live_component
            module={MidiRecorder}
            id="midi-recorder"
            editor_mode={@editor_mode}
            score={@session.score}
            ctx={@session.ctx}
            cursor={@session.cursor}
            recording?={@palette.recording?}
            click?={@palette.record_click?}
            count_in_bars={@palette.record_count_in}
          />
          <.live_component module={PaperToggle} id="score-paper-toggle" paper={@view.paper} />
        </:below_trailing>
      </.live_component>

      <.score_paper layout={@view.layout}>
        <.live_component
          module={ScoreCanvas}
          id="score-canvas"
          session={@session}
          engraved={@drawing.engraved}
          pieces={@drawing.pieces}
          geometry_json={@drawing.geometry_json}
          armed={@palette.armed}
          insert?={@palette.insert?}
          editor_mode={@editor_mode}
          layout={@view.layout}
          loading?={@drawing.loading?}
          show_note_names?={@current_scope.user.show_note_names}
        />
        <.unsaved_guard dirty?={@session.dirty?} />
        <.help_dialog shortcuts={Shortcuts.for_mode(@editor_mode)} />
        <.open_dialog
          dialog={@dialog}
          session={@session}
          scope={@current_scope}
          composition={@composition}
          version={@version}
          insert?={@palette.insert?}
          extras={@extras}
        />
        <.preferences_panel :if={@preferences?} scope={@current_scope} />
      </.score_paper>
    </Layouts.app>
    """
  end

  # Switching modes closes a right-click menu, but not a dialog.
  defp close_menu(%{assigns: %{dialog: {:menu, _menu}}} = socket),
    do: assign(socket, :dialog, nil)

  defp close_menu(socket), do: socket

  # Closing the Preferences panel, however it happened: back to what's
  # stored, which drops a preview that Save or Cancel didn't settle.
  defp closing_preferences(socket, true = _was_open?, false = _open?) do
    ViewChanges.follow_user(socket, Accounts.get_user!(socket.assigns.current_scope.user.id))
  end

  defp closing_preferences(socket, _was_open?, _open?), do: socket

  defp history_step(session, :undo), do: Session.undo(session)
  defp history_step(session, :redo), do: Session.redo(session)

  # Engraving and drawing a long score takes seconds, more than joining the
  # LiveView may: the join answers with a placeholder, and the score follows
  # as an ordinary update (`handle_info(:lay_out, ...)`).
  defp lay_out_after_join(socket) do
    if connected?(socket), do: send(self(), :lay_out)
    socket
  end

  # The flash for keys a take left out, outside `part`'s range.
  defp left_out(socket, 0, _part), do: socket

  defp left_out(socket, 1, part) do
    put_flash(socket, :info, "1 note outside the #{part.name}'s range was left out")
  end

  defp left_out(socket, count, part) do
    put_flash(socket, :info, "#{count} notes outside the #{part.name}'s range were left out")
  end

  defp narrow_selection_for(socket, :edit),
    do: update(socket, :session, &Session.collapse_selection/1)

  defp narrow_selection_for(socket, :play), do: socket
end
