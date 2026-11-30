defmodule DrawMusicWeb.EditorDraftTest do
  @moduledoc "Unsaved work survives a reload (`DrawMusicWeb.EditorLive.KeepDraft`)."
  use DrawMusicWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import DrawMusic.LibraryFixtures
  import DrawMusicWeb.EditorHelpers

  alias DrawMusic.Drafts
  alias DrawMusicWeb.LibraryComponents

  setup :register_and_log_in_user

  describe "the main page's new piece" do
    test "a reload brings back the notes, the meter and the undo history", %{conn: conn} do
      view = open(conn, ~p"/")
      add_note(view)
      apply_meter(view, "3")

      reloaded = open(conn, ~p"/")

      assert notes_of(reloaded) == [{0, 0, "C4", :quarter, 0}]
      assert session_of(reloaded).ctx.time_num == 3
      assert has_element?(reloaded, "#dirty-marker")

      reloaded |> element("#palette-undo") |> render_click()
      assert session_of(reloaded).ctx.time_num == 4
    end

    test "details given before the first save are kept", %{conn: conn} do
      view = open(conn, ~p"/")
      view |> element("#edit-details") |> render_click()
      view |> form("#details-form", composition: %{name: "Nocturne"}) |> render_submit()
      settled(view)

      reloaded = open(conn, ~p"/")
      assert has_element?(reloaded, "#composition-name", "Nocturne")
    end

    test "saving it leaves no draft: the main page opens blank again", %{conn: conn, user: user} do
      view = open(conn, ~p"/")
      add_note(view)
      view |> element("#save") |> render_click()
      view |> form("#save-as-form", composition: %{name: "Etude"}) |> render_submit()
      assert_redirect(view)

      # Dropped before the page leaves, so there is nothing to wait for.
      assert Drafts.fetch({user.id, :new}) == :error
      assert notes_of(open(conn, ~p"/")) == []
    end

    test "with nothing changed, nothing is kept", %{conn: conn, user: user} do
      view = open(conn, ~p"/")
      assert kept(view, {user.id, :new}) == :error
    end
  end

  describe "a saved version" do
    setup %{scope: scope} do
      version = version_fixture(scope)

      %{
        version: version,
        path: LibraryComponents.version_path(version.key.composition.id, version.key, 1)
      }
    end

    test "a reload brings back its unsaved edits", %{conn: conn, path: path} do
      view = open(conn, path)
      add_note(view)

      reloaded = open(conn, path)
      assert notes_of(reloaded) == [{0, 0, "C4", :quarter, 0}]
      assert has_element?(reloaded, "#dirty-marker")
    end

    test "Save drops the draft",
         %{conn: conn, path: path, user: user, version: version} do
      view = open(conn, path)
      add_note(view)
      key = {user.id, {:version, version.id}}
      assert {:ok, _draft} = kept(view, key)

      view |> element("#save") |> render_click()
      assert kept(view, key) == :error
    end

    test "a draft of one version doesn't open on another page", %{conn: conn, path: path} do
      add_note(open(conn, path))
      assert notes_of(open(conn, ~p"/")) == []
    end
  end

  describe "the restored notice" do
    test "shows only when work was brought back, and can be hidden", %{conn: conn} do
      view = open(conn, ~p"/")
      refute has_element?(view, "#restored-notice")
      add_note(view)

      reloaded = open(conn, ~p"/")
      assert has_element?(reloaded, "#restored-notice")

      reloaded |> element("#restored-notice-dismiss") |> render_click()
      refute has_element?(reloaded, "#restored-notice-discard")
      assert notes_of(reloaded) == [{0, 0, "C4", :quarter, 0}]
    end

    test "Discard on the main page starts a new piece", %{conn: conn, user: user} do
      add_note(open(conn, ~p"/"))
      reloaded = open(conn, ~p"/")

      reloaded |> element("#restored-notice-discard") |> render_click()

      assert {"/", _flash} = assert_redirect(reloaded)
      assert Drafts.fetch({user.id, :new}) == :error
      assert notes_of(open(conn, ~p"/")) == []
    end

    test "Discard on a saved version goes back to it as saved", %{conn: conn, scope: scope} do
      version = version_fixture(scope)
      path = LibraryComponents.version_path(version.key.composition.id, version.key, 1)
      add_note(open(conn, path))
      reloaded = open(conn, path)

      reloaded |> element("#restored-notice-discard") |> render_click()

      assert {^path, _flash} = assert_redirect(reloaded)
      fresh = open(conn, path)
      assert notes_of(fresh) == []
      refute has_element?(fresh, "#restored-notice")
    end

    test "saving in place hides it", %{conn: conn, scope: scope} do
      version = version_fixture(scope)
      path = LibraryComponents.version_path(version.key.composition.id, version.key, 1)
      add_note(open(conn, path))
      reloaded = open(conn, path)

      reloaded |> element("#save") |> render_click()
      refute has_element?(reloaded, "#restored-notice")
    end
  end

  defp add_note(view) do
    view |> element("#palette-quarter") |> render_click()
    place(view, 0, 0, "C4")
    settled(view)
  end

  defp apply_meter(view, time_num) do
    view |> element("#settings-button") |> render_click()

    settings = %{
      "key" => "c-major",
      "time_num" => time_num,
      "time_den" => "4",
      "time_symbol" => "none",
      "tempo_bpm" => "100",
      "tempo_marking" => "Moderato",
      "tempo_text" => "Moderato",
      "pickup_beats" => "0",
      "instrument" => "0"
    }

    view
    |> form("#settings-form", settings: Map.take(settings, ["tempo_marking"]))
    |> render_change()

    view |> form("#settings-form", settings: settings) |> render_submit()
    settled(view)
  end

  defp kept(view, key) do
    settled(view)
    Drafts.fetch(key)
  end

  defp open(conn, path) do
    {:ok, view, _html} = live(conn, path)
    placing_mode(view, :overlay)
  end

  # The draft is written just after a render, which can be after the test
  # has its reply: wait for the page's process to finish with it before
  # reading the store or opening the page again.
  defp settled(view) do
    _ = :sys.get_state(view.pid)
    view
  end
end
