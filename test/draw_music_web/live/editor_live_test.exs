defmodule DrawMusicWeb.EditorLiveTest do
  use DrawMusicWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import DrawMusic.AccountsFixtures
  import DrawMusic.LibraryFixtures
  import DrawMusic.MusicHelpers

  alias DrawMusic.Accounts
  alias DrawMusic.Music.{Context, Score}
  alias DrawMusicWeb.LibraryComponents

  setup :register_and_log_in_user

  test "the score hook is told whether to name the note being placed or dragged",
       %{conn: conn, scope: scope} do
    {:ok, view, _html} = live(conn, ~p"/")
    assert has_element?(view, "#score-editor[data-show-note-names='true']")

    {:ok, _user} = Accounts.update_user_preferences(scope, %{show_note_names: false})
    {:ok, view, _html} = live(conn, ~p"/")
    assert has_element?(view, "#score-editor[data-show-note-names='false']")
  end

  # The tools get the toolbar's full width, so nothing overlaps them; what
  # is in both modes sits in a thin strip above them, always in one place.
  test "the mode, view and saving controls sit in a strip above the tools", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/")

    for id <- ~w(palette-mode-edit palette-mode-play score-layout) do
      assert has_element?(view, "#palette-strip-left ##{id}"), id
    end

    # In the middle, so Save growing to "Save as new version" never moves them.
    for id <- ~w(midi-menu score-paper-toggle palette-help) do
      assert has_element?(view, "#palette-strip-middle ##{id}"), id
    end

    assert has_element?(view, "#palette-strip-right #save")
    assert has_element?(view, "#midi-menu-button", "MIDI capture")

    assert has_element?(view, "#palette-tools #settings-button")
    refute has_element?(view, "#palette-tools #save")
  end

  # A long score would otherwise be engraved and sent twice; the first,
  # static page only stands in until the LiveView connects.
  test "the static page says the score is loading; the live one draws it",
       %{conn: conn, scope: scope} do
    {version, id} = version_with_note(scope)

    static = conn |> get(path(version)) |> html_response(200) |> LazyHTML.from_document()
    assert Enum.count(LazyHTML.query(static, "#score-editor[data-loading='true']")) == 1
    assert Enum.empty?(LazyHTML.query(static, "#note-#{id}"))

    {:ok, view, _html} = live(conn, path(version))
    assert has_element?(view, "#score-editor[data-loading='false']")
    assert has_element?(view, "#note-#{id}")
  end

  describe "main page" do
    test "starts a blank, unsaved composition", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/")

      assert has_element?(view, "#composition-name", "Untitled")
      assert has_element?(view, "#unsaved")
      assert has_element?(view, "#score")
      refute has_element?(view, "#download-svg")
      refute has_element?(view, "#score [id^='note-']")
    end

    test "sends signed-out visitors to log in" do
      assert {:error, {:redirect, %{to: "/users/log-in"}}} = live(build_conn(), ~p"/")
    end
  end

  test "draws the score with its notes", %{conn: conn, scope: scope} do
    {version, note_id} = version_with_note(scope)
    {:ok, view, _html} = live(conn, path(version))

    assert has_element?(view, "#score")
    assert has_element?(view, "#note-#{note_id}")
  end

  test "starts in the preferred layout; the toggle switches it for the session only",
       %{conn: conn, scope: scope, user: user} do
    {version, _id} = version_with_note(scope)
    {:ok, view, _html} = live(conn, path(version))

    # Strip: one system.
    refute has_element?(view, "#system-1")

    view |> element("#score-layout-page") |> render_click()
    assert has_element?(view, "#system-1")
    assert Accounts.get_user!(user.id).score_layout == :strip

    # Opening and cancelling Preferences, the layout untouched, keeps it.
    view |> element("#account-menu-settings") |> render_click()
    view |> element("#preferences-form-cancel") |> render_click()
    assert has_element?(view, "#system-1")

    # A new editor starts from the preference again.
    {:ok, view, _html} = live(conn, path(version))
    refute has_element?(view, "#system-1")
  end

  test "starts on the preferred paper; Sheet switches it for the session only",
       %{conn: conn, scope: scope, user: user} do
    {:ok, _user} = Accounts.update_user_preferences(scope, %{score_paper: :black})
    {version, _id} = version_with_note(scope)
    {:ok, view, _html} = live(conn, path(version))
    assert has_element?(view, "#app-main[data-paper=black]")

    view |> element("#score-paper-toggle") |> render_click()

    assert has_element?(view, "#app-main[data-paper=white]")
    assert has_element?(view, "#score-paper-toggle[data-paper=white]")
    assert Accounts.get_user!(user.id).score_paper == :black

    {:ok, view, _html} = live(conn, path(version))
    assert has_element?(view, "#app-main[data-paper=black]")
  end

  test "a paper preference changed in the panel is followed", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/?panel=preferences")
    assert has_element?(view, "#app-main[data-paper=white]")

    view |> form("#preferences-form", user: %{score_paper: "black"}) |> render_change()
    assert has_element?(view, "#app-main[data-paper=black]")

    view |> element("#preferences-form-cancel") |> render_click()
    assert has_element?(view, "#app-main[data-paper=white]")
  end

  test "a layout preference changed in the panel is followed", %{conn: conn, scope: scope} do
    {version, _id} = version_with_note(scope)
    {:ok, view, _html} = live(conn, path(version) <> "?panel=preferences")

    view |> form("#preferences-form", user: %{score_layout: "page"}) |> render_change()
    assert has_element?(view, "#system-1")

    view |> element("#preferences-form-cancel") |> render_click()
    refute has_element?(view, "#system-1")
  end

  test "someone else's version, or an unknown key, is not found", %{conn: conn, scope: scope} do
    {theirs, _id} = version_with_note(user_scope_fixture())
    assert_raise Ecto.NoResultsError, fn -> live(conn, path(theirs)) end

    {mine, _id} = version_with_note(scope)
    bad_key = String.replace(path(mine), "c-major", "h-major")
    assert_raise Ecto.NoResultsError, fn -> live(conn, bad_key) end
  end

  describe "SVG download" do
    test "is a page-layout SVG with Bravura embedded", %{conn: conn, scope: scope} do
      {version, note_id} = version_with_note(scope)
      conn = get(conn, path(version) <> "/score.svg")

      assert response_content_type(conn, :svg) =~ "image/svg+xml"
      assert [disposition] = get_resp_header(conn, "content-disposition")
      assert disposition =~ "attachment"

      body = response(conn, 200)

      # Browsers parse image/svg+xml strictly: it must be well-formed XML.
      assert {_doc, _rest} = body |> :binary.bin_to_list() |> :xmerl_scan.string(quiet: true)

      assert body =~ "@font-face"
      assert body =~ ~s(id="note-#{note_id}")
      assert body =~ ~s(id="system-1")
    end

    test "MIDI download is a Standard MIDI File", %{conn: conn, scope: scope} do
      {version, _note_id} = version_with_note(scope)
      conn = get(conn, path(version) <> "/score.mid")

      assert response_content_type(conn, :mid) =~ "audio/midi"
      assert [disposition] = get_resp_header(conn, "content-disposition")
      assert disposition =~ ".mid"
      assert <<"MThd", _rest::binary>> = response(conn, 200)
    end

    test "is not available for someone else's version", %{conn: conn} do
      {theirs, _id} = version_with_note(user_scope_fixture())
      assert_error_sent 404, fn -> get(conn, path(theirs) <> "/score.svg") end
    end
  end

  defp path(version),
    do: LibraryComponents.version_path(version.key.composition.id, version.key, version.number)

  # Eight bars: too many for one page-layout system.
  defp version_with_note(scope) do
    {score, id} =
      note!(Score.new(8), %Context{}, 0, "E5", %{staff: :treble, offset: 0, value: :quarter})

    {version_fixture(scope, version: %{score: score}), id}
  end
end
