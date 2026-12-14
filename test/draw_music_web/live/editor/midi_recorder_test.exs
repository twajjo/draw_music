defmodule DrawMusicWeb.Editor.MidiRecorderTest do
  @moduledoc "The Record button's server side; the click and the keys are the browser's."
  use DrawMusicWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import DrawMusic.LibraryFixtures
  import DrawMusicWeb.EditorHelpers

  alias DrawMusic.Music.{Measure, Part, Score, Session}
  alias DrawMusicWeb.LibraryComponents

  setup :register_and_log_in_user

  # 4/4 at the default tempo: a bar is 3840 ticks.
  @bar 3840

  setup ctx do
    flute = Part.new(73)
    %{view: open(ctx, [flute]), flute: flute}
  end

  test "is on the page, hidden until the browser shows it has Web MIDI", %{view: view} do
    assert has_element?(view, "#midi-recorder.hidden[phx-hook]")
    assert has_element?(view, "#midi-recorder-button", "Record")
  end

  test "Record pushes the click schedule, from the start of the cursor's bar", %{view: view} do
    tell(view, {:session, &Session.put_cursor(&1, @bar + 960)})

    view |> element("#midi-recorder-button") |> render_click()

    assert_push_event(view, "recorder:start", %{
      clicks: clicks,
      beats_per_bar: 4,
      sounding: true
    })

    # One bar of count-in, then the beats from the take's start.
    assert Enum.count(clicks, fn [at_ms, _accent?] -> at_ms < 0 end) == 4
    assert [0.0, true] in Enum.map(clicks, fn [at_ms, accent?] -> [at_ms * 1.0, accent?] end)
    assert has_element?(view, "#midi-recorder-button", "Stop")
    assert has_element?(view, "#midi-recorder-light.animate-pulse")

    send_take(view, [[72, 0, 450]])

    # In the second bar, on its first beat.
    assert [{1, 0, "C5", _value, _voice}] = notes_of(view)
  end

  test "a take sent back lands in the part, and the button reads Record again", ctx do
    start(ctx.view)
    send_take(ctx.view, [[72, 0, 450], [74, 500, 950]])

    assert Enum.map(placed(ctx.view), & &1.part_id) == [ctx.flute.id, ctx.flute.id]
    assert has_element?(ctx.view, "#midi-recorder-button", "Record")
    refute :sys.get_state(ctx.view.pid).socket.assigns.palette.recording?
  end

  test "Stop asks the browser for the take", %{view: view} do
    start(view)

    view |> element("#midi-recorder-button") |> render_click()

    assert_push_event(view, "recorder:stop", %{})
  end

  test "Record is disabled in Play mode", %{view: view} do
    view |> element("#palette-mode-play") |> render_click()

    assert has_element?(view, "#midi-recorder-button[disabled]")
  end

  test "a forged take is ignored, and recording ends", %{view: view} do
    start(view)
    send_take(view, [[72, 0.5, 450]])

    assert placed(view) == []
    assert has_element?(view, "#midi-recorder-button", "Record")
  end

  test "a take that wasn't asked for is ignored", %{view: view} do
    send_take(view, [[72, 0, 450]])
    assert placed(view) == []
  end

  test "leaving Edit mode mid-take drops it; a take sent later is ignored", %{view: view} do
    start(view)
    tell(view, {:mode, :play})
    tell(view, {:mode, :edit})

    assert has_element?(view, "#midi-recorder-button", "Record")
    send_take(view, [[72, 0, 450]])
    assert placed(view) == []
  end

  test "with the cursor past the last bar, the take starts a new bar", %{view: view} do
    tell(view, {:session, &Session.put_cursor(&1, 2 * @bar)})
    start(view)
    send_take(view, [[72, 0, 450]])

    assert [{2, 0, "C5", _value, _voice}] = notes_of(view)
  end

  # A stored version of `parts`, open in the editor.
  defp open(ctx, parts) do
    score = %{Score.new() | parts: parts, measures: [Measure.new(), Measure.new()]}
    version = version_fixture(ctx.scope, version: %{score: score})
    path = LibraryComponents.version_path(version.key.composition.id, version.key, version)
    {:ok, view, _html} = live(ctx.conn, path)
    view
  end

  defp placed(view), do: for(m <- session_of(view).score.measures, n <- m.notes, do: n)

  defp send_take(view, notes) do
    view |> element("#midi-recorder") |> render_hook("take", %{"notes" => notes})
  end

  defp start(view) do
    view |> element("#midi-recorder-button") |> render_click()
    assert_push_event(view, "recorder:start", %{})
  end

  # An intent, as a component would send it; render waits for it.
  defp tell(view, intent) do
    send(view.pid, {:editor, intent})
    render(view)
  end
end
