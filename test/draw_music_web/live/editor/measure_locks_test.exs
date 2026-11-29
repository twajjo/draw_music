defmodule DrawMusicWeb.Editor.MeasureLocksTest do
  @moduledoc "The lock buttons, the tint and the lock's menu over the score."
  use DrawMusicWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import DrawMusicWeb.EditorHelpers

  setup :register_and_log_in_user

  setup %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/")
    %{view: view}
  end

  test "a click locks a bar, a neighbour joins, and the run is tinted", %{view: view} do
    refute has_element?(view, "[id$='-locked']")

    view |> element("#measure-1-lock") |> render_click()
    view |> element("#measure-2-lock") |> render_click()

    assert has_element?(view, "#measure-1-lock[aria-pressed=true]")
    assert has_element?(view, "#measure-2-lock[aria-pressed=true]")
    assert has_element?(view, "#measure-1-locked")
    assert has_element?(view, "#measure-2-locked")
    refute has_element?(view, "#measure-0-locked")
  end

  test "only a bar at either end of the run can be unlocked", %{view: view} do
    for index <- 0..2, do: view |> element("#measure-#{index}-lock") |> render_click()

    view |> element("#measure-1-lock") |> render_click()
    assert has_element?(view, "#flash-error", "either end")
    assert has_element?(view, "#measure-1-locked")

    view |> element("#measure-2-lock") |> render_click()
    refute has_element?(view, "#measure-2-locked")
  end

  test "a locked bar's menu sets what happens to music pushed past, or unlocks all",
       %{view: view} do
    view |> element("#measure-1-lock") |> render_click()
    view |> element("#measure-locks") |> render_hook("open_menu", %{"index" => "1"})
    assert has_element?(view, "#lock-menu-refuse[aria-checked=true]")

    view |> element("#lock-menu-drop") |> render_click()
    assert session_of(view).lock.overflow == :drop
    refute has_element?(view, "#lock-menu")

    view |> element("#measure-locks") |> render_hook("open_menu", %{"index" => "1"})
    view |> element("#lock-menu-unlock-all") |> render_click()
    assert session_of(view).lock == nil
    refute has_element?(view, "#measure-1-locked")
  end

  test "an unlocked bar has no menu", %{view: view} do
    view |> element("#measure-locks") |> render_hook("open_menu", %{"index" => "0"})
    refute has_element?(view, "#lock-menu")
  end

  test "the locks are Edit mode's", %{view: view} do
    view |> element("#palette-mode-play") |> render_click()
    refute has_element?(view, "#measure-0-lock")
  end
end
