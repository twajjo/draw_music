defmodule DrawMusicWeb.Editor.RecordingTest do
  @moduledoc "The editor applying a recorded take (`{:take, take}`)."
  use DrawMusicWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import DrawMusic.LibraryFixtures
  import DrawMusicWeb.EditorHelpers

  alias DrawMusic.Music.{Measure, Part, PlayedNote, Score}
  alias DrawMusicWeb.EditorSupport.Take
  alias DrawMusicWeb.LibraryComponents

  setup :register_and_log_in_user

  setup ctx do
    flute = Part.new(73)
    piano = Part.grand(0)
    view = open(ctx, [flute, piano])
    tell(view, {:palette, %{midi_part_id: flute.id}})
    %{view: view, flute: flute, piano: piano}
  end

  test "a take goes into the chosen part, as one undo step", ctx do
    take(ctx.view, [played(72, 0, 450), played(74, 500, 950)])

    assert Enum.map(placed(ctx.view), & &1.part_id) == [ctx.flute.id, ctx.flute.id]

    tell(ctx.view, {:history, :undo})
    assert placed(ctx.view) == []
  end

  test "keys played while recording aren't placed by step entry", ctx do
    tell(ctx.view, {:palette, %{recording?: true}})

    ctx.view |> element("#midi-menu") |> render_hook("play_keys", %{"notes" => [72]})

    assert placed(ctx.view) == []
  end

  test "keys out of the part's range are left out, and the flash says how many", ctx do
    take(ctx.view, [played(40, 0, 450), played(72, 0, 450)])

    assert [%{part_id: id}] = placed(ctx.view)
    assert id == ctx.flute.id
    assert has_element?(ctx.view, "#flash-info", "1 note outside the Flute's range was left out")
  end

  test "a take with nothing to place says so", ctx do
    take(ctx.view, [])

    assert placed(ctx.view) == []
    assert has_element?(ctx.view, "#flash-error", "Nothing was played")
  end

  test "a take in Play mode is ignored", ctx do
    tell(ctx.view, {:mode, :play})
    take(ctx.view, [played(72, 0, 450)])

    assert placed(ctx.view) == []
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

  defp played(midi, on_ms, off_ms), do: %PlayedNote{midi: midi, on_ms: on_ms, off_ms: off_ms}

  defp take(view, notes), do: tell(view, {:take, %Take{from_tick: 0, notes: notes}})

  # An intent, as a component would send it; render waits for it.
  defp tell(view, intent) do
    send(view.pid, {:editor, intent})
    render(view)
  end
end
