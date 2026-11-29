defmodule DrawMusicWeb.Editor.MidiMenuTest do
  @moduledoc "The MIDI menu's server side; Web MIDI itself is the browser's."
  use DrawMusicWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import DrawMusicWeb.EditorHelpers

  setup :register_and_log_in_user

  setup %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/")
    %{view: placing_mode(view, :overlay)}
  end

  test "is on the page, left hidden until the browser shows it has Web MIDI", %{view: view} do
    assert has_element?(view, "#midi-menu.hidden[phx-hook]")
    assert has_element?(view, "#midi-menu-length-picked[aria-checked=true]")
  end

  test "keys played in Edit mode are entered at the cursor", %{view: view} do
    keys(view, %{"notes" => [60, 64]})
    keys(view, %{"notes" => [67]})

    assert notes_of(view) == [
             {0, 0, "C4", :quarter, 0},
             {0, 0, "E4", :quarter, 0},
             {0, 960, "G4", :quarter, 0}
           ]
  end

  test "the session's length rule is switched here, and timed keys follow it", %{view: view} do
    view |> element("#midi-menu-length-held") |> render_click()
    assert has_element?(view, "#midi-menu-length-held[aria-checked=true]")
    assert :sys.get_state(view.pid).socket.assigns.palette.midi_length == :held

    keys(view, %{"notes" => [60], "held_ms" => 1200})
    assert notes_of(view) == [{0, 0, "C4", :half, 0}]
  end

  test "in Play mode keys only sound, and the length can't be switched", %{view: view} do
    view |> element("#palette-mode-play") |> render_click()

    keys(view, %{"notes" => [60]})
    assert notes_of(view) == []
    assert has_element?(view, "#midi-menu-length-held[disabled]")
  end

  test "malformed keys are ignored", %{view: view} do
    keys(view, %{"notes" => [200]})
    keys(view, %{"notes" => "C4"})
    assert notes_of(view) == []
  end

  defp keys(view, params), do: view |> element("#midi-menu") |> render_hook("play_keys", params)
end
