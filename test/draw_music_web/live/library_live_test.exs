defmodule DrawMusicWeb.LibraryLiveTest do
  use DrawMusicWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import DrawMusic.AccountsFixtures
  import DrawMusic.LibraryFixtures

  alias DrawMusic.Library
  alias DrawMusic.Music.Part

  setup :register_and_log_in_user

  describe "library" do
    test "lists the user's own compositions only", %{conn: conn, scope: scope} do
      mine = version_fixture(scope)
      theirs = version_fixture(user_scope_fixture())

      {:ok, view, _html} = live(conn, ~p"/compositions")

      assert has_element?(view, "#version-#{mine.id}")
      refute has_element?(view, "#version-#{theirs.id}")
    end

    test "each version has an edit button naming its key, and a delete button that asks first",
         %{conn: conn, scope: scope} do
      version = version_fixture(scope)
      {:ok, view, _html} = live(conn, ~p"/compositions")

      assert has_element?(view, "#version-#{version.id}", "C major · v1")
      assert has_element?(view, "#delete-version-#{version.id}[data-confirm]")
    end

    test "a key with several arrangements names each version's; a key with one doesn't",
         %{conn: conn, scope: scope} do
      piano = version_fixture(scope)
      {:ok, flute} = Library.save_new_version(scope, piano.key, version_attrs(%{instrument: 73}))

      {:ok, g_major} =
        Library.save_in_arrangement(
          scope,
          piano.key.composition,
          key_attrs(%{sf: 1, mode: :major}),
          [Part.grand(0)],
          version_attrs()
        )

      {:ok, view, _html} = live(conn, ~p"/compositions")

      assert has_element?(view, "#version-#{piano.id}", "C major · Acoustic Grand Piano · v1")
      assert has_element?(view, "#version-#{flute.id}", "C major · Flute · v1")
      assert has_element?(view, "#version-#{g_major.id}", "G major · v1")
      refute has_element?(view, "#version-#{g_major.id}", "Piano")
    end

    test "deleting one key's version keeps the composition's others", %{conn: conn, scope: scope} do
      c_major = version_fixture(scope)
      composition = c_major.key.composition

      {:ok, d_minor} =
        Library.save_in_arrangement(
          scope,
          composition,
          key_attrs(%{sf: -1, mode: :minor}),
          [Part.grand(0)],
          version_attrs()
        )

      {:ok, view, _html} = live(conn, ~p"/compositions")

      view |> element("#delete-version-#{c_major.id}") |> render_click()

      refute has_element?(view, "#version-#{c_major.id}")
      assert has_element?(view, "#version-#{d_minor.id}", "D minor · v1")
    end

    test "deleting a composition's only version deletes the composition",
         %{conn: conn, scope: scope} do
      version = version_fixture(scope)
      {:ok, view, _html} = live(conn, ~p"/compositions")

      view |> element("#delete-version-#{version.id}") |> render_click()

      refute has_element?(view, "#version-#{version.id}")
      assert Library.list_compositions(scope) == []
    end

    test "requires signing in" do
      assert {:error, {:redirect, %{to: "/users/log-in"}}} = live(build_conn(), ~p"/compositions")
    end
  end
end
