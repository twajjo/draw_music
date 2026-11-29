defmodule DrawMusicWeb.EditorArrangementAddressTest do
  @moduledoc "A version in an arrangement with a slug has it in its address."
  use DrawMusicWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import DrawMusic.LibraryFixtures

  alias DrawMusic.Library
  alias DrawMusicWeb.LibraryComponents

  setup :register_and_log_in_user

  test "the flute arrangement's v1 opens at its own address, beside the piano's v1",
       %{conn: conn, scope: scope} do
    piano = version_fixture(scope)
    {:ok, flute} = Library.save_new_version(scope, piano.key, version_attrs(%{instrument: 73}))
    id = piano.key.composition.id

    path = LibraryComponents.version_path(id, piano.key, flute)
    assert path == "/compositions/#{id}/c-major/flute/v/1"

    assert LibraryComponents.version_path(id, piano.key, piano) ==
             "/compositions/#{id}/c-major/v/1"

    {:ok, view, _html} = live(conn, path)
    assert has_element?(view, "#version-instrument", "For Flute")
  end
end
