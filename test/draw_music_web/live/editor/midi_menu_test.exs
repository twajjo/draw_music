defmodule DrawMusicWeb.Editor.MidiMenuTest do
  @moduledoc "The MIDI menu's server side; Web MIDI itself is the browser's."
  use DrawMusicWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import DrawMusic.LibraryFixtures
  import DrawMusicWeb.EditorHelpers

  alias DrawMusic.Music.{Measure, Part, Score}
  alias DrawMusicWeb.LibraryComponents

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

  describe "Into part" do
    setup do
      %{flute: Part.new(73), piano: Part.grand(0)}
    end

    test "lists the parts, starting on the first grand part", ctx do
      view = open(ctx, [ctx.flute, ctx.piano])

      assert has_element?(view, "#midi-menu-part option[value='#{ctx.flute.id}']", "Flute")
      assert has_element?(view, "#midi-menu-part option[selected][value='#{ctx.piano.id}']")
    end

    test "keys go into the chosen part; the button's label stays", ctx do
      view = open(ctx, [ctx.flute, ctx.piano])

      choose_part(view, ctx.flute.id)
      keys(view, %{"notes" => [72]})

      assert [%{part_id: id}] = placed(view)
      assert id == ctx.flute.id
      assert has_element?(view, "#midi-menu-part option[selected][value='#{ctx.flute.id}']")
      assert has_element?(view, "#midi-menu-button", "MIDI capture")
      refute has_element?(view, "#midi-menu-button", "Flute")
    end

    test "a part that isn't the score's is ignored", ctx do
      view = open(ctx, [ctx.flute, ctx.piano])
      choose_part(view, ctx.flute.id)

      choose_part(view, "zz")

      assert has_element?(view, "#midi-menu-part option[selected][value='#{ctx.flute.id}']")
      keys(view, %{"notes" => [72]})
      assert [%{part_id: id}] = placed(view)
      assert id == ctx.flute.id
    end

    test "a chord with a key outside the part's range is refused whole", ctx do
      view = open(ctx, [ctx.piano])

      # The piano's lowest key is A0, MIDI 21.
      keys(view, %{"notes" => [20, 60]})

      assert placed(view) == []
      assert has_element?(view, "#flash-error")
    end

    test "a removed chosen part falls back to the default", ctx do
      view = open(ctx, [ctx.flute, ctx.piano])
      choose_part(view, ctx.flute.id)

      view |> element("#parts-button") |> render_click()
      view |> element("#part-#{ctx.flute.id}-remove") |> render_click()
      view |> element("#parts-form") |> render_submit()

      assert has_element?(view, "#midi-menu-part option[selected][value='#{ctx.piano.id}']")
      keys(view, %{"notes" => [60]})
      assert [%{part_id: id}] = placed(view)
      assert id == ctx.piano.id
    end

    test "once keys go in, the default part stays put when parts are added", ctx do
      view = open(ctx, [ctx.flute])
      keys(view, %{"notes" => [72]})

      view |> element("#parts-button") |> render_click()
      view |> element("#parts-add") |> render_click()
      view |> element("#parts-form") |> render_submit()

      assert has_element?(view, "#midi-menu-part option[selected][value='#{ctx.flute.id}']")
      keys(view, %{"notes" => [74]})
      assert Enum.map(placed(view), & &1.part_id) == [ctx.flute.id, ctx.flute.id]
    end

    test "the menu names the part keys sound on", ctx do
      view = open(ctx, [ctx.flute, ctx.piano])
      assert has_element?(view, "#midi-menu[data-part='#{ctx.piano.id}']")

      choose_part(view, ctx.flute.id)
      assert has_element?(view, "#midi-menu[data-part='#{ctx.flute.id}']")
    end

    test "with one part there's nothing to choose", ctx do
      view = open(ctx, [ctx.piano])
      assert has_element?(view, "#midi-menu-part[disabled]")
    end
  end

  describe "Recording settings" do
    test "the click, the count-in and the grid are set for the session", %{view: view} do
      assert has_element?(view, "#midi-menu-record-click-on[aria-checked=true]")
      assert has_element?(view, "#midi-menu-record-count-in-1[aria-checked=true]")
      assert has_element?(view, "#midi-menu-record-grid-sixteenth[aria-checked=true]")

      view |> element("#midi-menu-record-click-off") |> render_click()
      view |> element("#midi-menu-record-count-in-2") |> render_click()
      view |> element("#midi-menu-record-grid-eighth") |> render_click()

      palette = :sys.get_state(view.pid).socket.assigns.palette

      assert {palette.record_click?, palette.record_count_in, palette.record_grid} ==
               {false, 2, :eighth}

      assert has_element?(view, "#midi-menu-record-grid-eighth[aria-checked=true]")
    end

    test "bad values are ignored", %{view: view} do
      for params <- [
            %{"field" => "click", "value" => "loud"},
            %{"field" => "count_in", "value" => "3"},
            %{"field" => "grid", "value" => "half"},
            %{"field" => "tempo", "value" => "1"},
            %{}
          ] do
        view |> element("#midi-menu") |> render_hook("set_record", params)
      end

      palette = :sys.get_state(view.pid).socket.assigns.palette

      assert {palette.record_click?, palette.record_count_in, palette.record_grid} ==
               {true, 1, :sixteenth}
    end

    test "they can't change while a take records", %{view: view} do
      send(view.pid, {:editor, {:palette, %{recording?: true}}})

      assert has_element?(view, "#midi-menu-record-grid-eighth[disabled]")

      view
      |> element("#midi-menu")
      |> render_hook("set_record", %{"field" => "grid", "value" => "eighth"})

      assert :sys.get_state(view.pid).socket.assigns.palette.record_grid == :sixteenth
    end
  end

  defp choose_part(view, id) do
    view |> element("#midi-menu-part-form") |> render_change(%{"part" => id})
  end

  # A stored version of `parts`, open in the editor.
  defp open(ctx, parts) do
    score = %{Score.new() | parts: parts, measures: [Measure.new()]}
    version = version_fixture(ctx.scope, version: %{score: score})
    path = LibraryComponents.version_path(version.key.composition.id, version.key, version)
    {:ok, view, _html} = live(ctx.conn, path)
    view
  end

  defp placed(view), do: for(m <- session_of(view).score.measures, n <- m.notes, do: n)

  defp keys(view, params), do: view |> element("#midi-menu") |> render_hook("play_keys", params)
end
