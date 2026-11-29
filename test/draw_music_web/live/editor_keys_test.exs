defmodule DrawMusicWeb.EditorKeysTest do
  @moduledoc "Keys played on a MIDI keyboard, entered at the cursor (the `{:keys, _}` intent)."
  use DrawMusicWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import DrawMusicWeb.EditorHelpers

  alias DrawMusic.Accounts
  alias DrawMusicWeb.EditorSupport.KeysPlayed

  setup :register_and_log_in_user

  test "keys go in at the start, then the cursor moves on after each entry", %{conn: conn} do
    view = open(conn)

    play(view, [60, 64])
    play(view, [62])

    assert notes_of(view) == [
             {0, 0, "C4", :quarter, 0},
             {0, 0, "E4", :quarter, 0},
             {0, 960, "D4", :quarter, 0}
           ]

    assert session_of(view).cursor == 1920
  end

  test "the palette's picked value sets the length, and one press is one undo step",
       %{conn: conn} do
    view = open(conn)
    view |> element("#palette-eighth") |> render_click()

    play(view, [60, 48])
    assert Enum.sort(notes_of(view)) == [{0, 0, "C3", :eighth, 0}, {0, 0, "C4", :eighth, 0}]

    view |> element("#palette-undo") |> render_click()
    assert notes_of(view) == []
  end

  test "with the held preference, how long the keys were held sets the length",
       %{conn: conn, scope: scope} do
    {:ok, _user} = Accounts.update_user_preferences(scope, %{midi_length: :held})
    view = open(conn)

    # 100 BPM: a half note lasts 1.2 s.
    play(view, [60], 1200)
    assert notes_of(view) == [{0, 0, "C4", :half, 0}]
  end

  test "in Play mode, keys only sound", %{conn: conn} do
    view = open(conn)
    view |> element("#palette-mode-play") |> render_click()

    play(view, [60])
    assert notes_of(view) == []
  end

  defp open(conn) do
    {:ok, view, _html} = live(conn, ~p"/")
    placing_mode(view, :overlay)
  end

  defp play(view, midis, held_ms \\ nil) do
    send(view.pid, {:editor, {:keys, %KeysPlayed{midis: midis, held_ms: held_ms}}})
    _ = render(view)
  end
end
