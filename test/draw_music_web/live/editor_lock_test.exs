defmodule DrawMusicWeb.EditorLockTest do
  @moduledoc "Insert edits stop at locked measures (the lock is chosen here through the session)."
  use DrawMusicWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import DrawMusicWeb.EditorHelpers

  alias DrawMusic.Music.Session
  alias DrawMusicWeb.EditorSupport.KeysPlayed

  setup :register_and_log_in_user

  setup %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/")
    # Insert mode (the default). Bar 0: four quarters; bar 1: one half.
    view |> element("#palette-quarter") |> render_click()
    for offset <- [0, 960, 1920, 2880], do: place(view, 0, offset, "C4")
    view |> element("#palette-half") |> render_click()
    place(view, 1, 0, "G4")
    %{view: view}
  end

  test "a full locked bar refuses a placing that would push music out of it", %{view: view} do
    lock(view, 0)
    view |> element("#palette-quarter") |> render_click()
    place(view, 0, 960, "E4")

    assert has_element?(view, "#flash-error", "locked measures")
    assert {1, 0, "G4", :half, 0} in notes_of(view)
    refute Enum.any?(notes_of(view), &match?({_bar, _offset, "E4", _value, _dots}, &1))
  end

  test "with the drop rule, what's pushed past the locked bar goes; later bars stay",
       %{view: view} do
    lock(view, 0)
    session(view, &Session.set_lock_overflow(&1, :drop))
    view |> element("#palette-quarter") |> render_click()
    place(view, 0, 960, "E4")

    bar0 = for {0, offset, spn, _value, _dots} <- notes_of(view), do: {offset, spn}
    assert bar0 == [{0, "C4"}, {960, "E4"}, {1920, "C4"}, {2880, "C4"}]
    assert {1, 0, "G4", :half, 0} in notes_of(view)
  end

  test "deleting in a locked bar leaves rests at its end; later bars don't move",
       %{view: view} do
    lock(view, 0)

    first =
      Enum.find(session_of(view).score.measures |> hd() |> Map.get(:notes), &(&1.offset == 0))

    canvas_hook(view, "select", %{"ids" => [first.id]})
    canvas_hook(view, "delete", %{})

    assert {1, 0, "G4", :half, 0} in notes_of(view)
    assert length(for {0, _o, _s, _v, _d} <- notes_of(view), do: :note) == 3
  end

  test "an edit before the locked bars stops at them", %{view: view} do
    lock(view, 1)
    view |> element("#palette-quarter") |> render_click()
    place(view, 0, 960, "E4")

    assert has_element?(view, "#flash-error", "locked measures")
    assert {1, 0, "G4", :half, 0} in notes_of(view)
  end

  test "MIDI entry meets the same wall", %{view: view} do
    lock(view, 0)
    session(view, &Session.put_cursor(&1, 960))
    send(view.pid, {:editor, {:keys, %KeysPlayed{midis: [64]}}})

    assert has_element?(view, "#flash-error", "locked measures")
  end

  describe "← / → with measures locked" do
    test "music can't move into the locked run", %{view: view} do
      lock(view, 1)
      select_at(view, 0, 2880)
      canvas_hook(view, "move", %{"dir" => "right"})

      assert has_element?(view, "#flash-error", "Locked measures keep their music in")
      assert {0, 2880, "C4", :quarter, 0} in notes_of(view)
      assert {1, 0, "G4", :half, 0} in notes_of(view)
    end

    test "the run's music can't move out of it", %{view: view} do
      lock(view, 1)
      select_at(view, 1, 0)
      canvas_hook(view, "move", %{"dir" => "left"})

      assert has_element?(view, "#flash-error", "Locked measures keep their music in")
      assert {1, 0, "G4", :half, 0} in notes_of(view)
    end

    test "inside the run, music moves as usual", %{view: view} do
      lock(view, 0)
      select_at(view, 0, 0)
      canvas_hook(view, "move", %{"dir" => "right"})

      refute has_element?(view, "#flash-error")
      assert {0, 960, "C4", :quarter, 0} in notes_of(view)
    end
  end

  defp select_at(view, bar, offset) do
    note = Enum.find(Enum.at(session_of(view).score.measures, bar).notes, &(&1.offset == offset))
    canvas_hook(view, "select", %{"ids" => [note.id]})
  end

  defp lock(view, index) do
    session(view, fn session ->
      {:ok, session} = Session.lock_measure(session, index)
      session
    end)
  end

  defp session(view, fun) do
    send(view.pid, {:editor, {:session, fun}})
    _ = render(view)
  end
end
