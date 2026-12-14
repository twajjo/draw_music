defmodule DrawMusicWeb.Editor.TransportTest do
  use DrawMusicWeb.ConnCase, async: true

  import Phoenix.LiveViewTest

  alias DrawMusic.Engraving.Layout
  alias DrawMusic.Music.{Context, Note, Part, Score, Session}
  alias DrawMusicWeb.ComponentHostLive
  alias DrawMusicWeb.Editor.Transport

  setup :register_and_log_in_user

  # Two bars of 4/4: a C4 quarter on beat 1 of each.
  setup do
    ctx = %Context{}
    notes = [note(0), note(3840)]
    [first, second] = Score.new(2).measures

    score = %Score{
      measures: [%{first | notes: [hd(notes)]}, %{second | notes: [List.last(notes)]}]
    }

    attrs = %{
      score: score,
      ctx: ctx,
      selection: MapSet.new(),
      engraved: Layout.layout(score, ctx),
      editor_mode: :play,
      lines?: true
    }

    %{attrs: attrs, notes: notes}
  end

  test "Play plays; again pauses; again resumes", %{conn: conn, attrs: attrs} do
    view = host(conn, attrs)

    click(view, "#palette-play")
    assert_push_event(view, "play", %{events: [_first, _second], loop: false})
    assert has_element?(view, "#palette-play[aria-pressed=true]", "Pause")

    click(view, "#palette-play")
    assert_push_event(view, "pause", %{})
    assert has_element?(view, "#palette-play", "Resume")

    click(view, "#palette-play")
    assert_push_event(view, "resume", %{})
  end

  test "Loop is pushed and played with", %{conn: conn, attrs: attrs} do
    view = host(conn, attrs)

    click(view, "#palette-loop")
    assert_push_event(view, "loop", %{on: true})

    click(view, "#palette-play")
    assert_push_event(view, "play", %{loop: true})
  end

  test "before playing, a skip moves the playhead, not the selection", %{
    conn: conn,
    attrs: attrs
  } do
    view = host(conn, attrs)
    click(view, "#palette-skip-measure")

    assert has_element?(view, "#transport[data-play-start='3840']")
    refute_receive {:component_sent, _anything}

    click(view, "#palette-play")
    assert_push_event(view, "play", %{at: at, anchors: [%{tick: 0} | _rest]})
    assert_in_delta at, 2.4, 1.0e-9
  end

  test "choosing measures selects them; they're locked while playing", %{
    conn: conn,
    attrs: attrs,
    notes: [_c, second]
  } do
    view = host(conn, attrs)
    view |> element("#play-measures-form") |> render_change(%{"first" => "2", "last" => "2"})

    assert_receive {:component_sent, {:editor, {:session, select}}}
    selection = select.(Session.new(attrs.score, attrs.ctx)).selection
    assert second.id in selection

    click(view, "#palette-play")
    assert has_element?(view, "#play-from[disabled]")
    assert has_element?(view, "#play-whole-piece[disabled]")
  end

  test "⏭ while playing: with Loop, back to the start; without, stop at the end", %{
    conn: conn,
    attrs: attrs
  } do
    view = host(conn, attrs)
    click(view, "#palette-loop")
    click(view, "#palette-play")
    click(view, "#palette-to-end")
    assert_push_event(view, "rewind", %{})
    assert has_element?(view, "#palette-play[aria-pressed=true]")

    click(view, "#palette-loop")
    click(view, "#palette-to-end")
    assert_push_event(view, "stop", %{})
    assert has_element?(view, "#transport[data-play-start='7680']")
  end

  test "while playing, a skip goes to the browser with where measures start", %{
    conn: conn,
    attrs: attrs
  } do
    view = host(conn, attrs)
    click(view, "#palette-play")
    click(view, "#palette-skip-measure")

    assert_push_event(view, "skip", %{by: "measure", back: false, starts: [0, 3840]})
  end

  test "nothing to play reports a message", %{conn: conn, attrs: attrs} do
    score = Score.new(1)
    view = host(conn, %{attrs | score: score, engraved: Layout.layout(score, attrs.ctx)})
    click(view, "#palette-play")

    refute_push_event(view, "play", _payload)
    assert_receive {:component_sent, {:editor, {:flash, :error, "Nothing to play here."}}}
  end

  test "a new score stops playback", %{conn: conn, attrs: attrs} do
    view = host(conn, attrs)
    click(view, "#palette-play")

    give(view, %{score: Score.new(2)})
    assert_push_event(view, "stop", %{})
    assert has_element?(view, "#palette-play", "Play")
  end

  test "a new selection drops a paused span; while playing it doesn't", %{
    conn: conn,
    attrs: attrs,
    notes: [c, second]
  } do
    view = host(conn, attrs)
    click(view, "#palette-play")

    give(view, %{selection: MapSet.new([c.id])})
    refute_push_event(view, "stop", _payload)

    click(view, "#palette-play")
    give(view, %{selection: MapSet.new([second.id])})
    assert_push_event(view, "stop", %{})
    assert has_element?(view, "#palette-play", "Play")
  end

  test "Edit mode stops playback and hides the controls, but keeps the transport", %{
    conn: conn,
    attrs: attrs
  } do
    view = host(conn, attrs)
    click(view, "#palette-play")
    assert_push_event(view, "play", _payload)

    give(view, %{editor_mode: :edit})
    assert_push_event(view, "stop", %{})
    refute has_element?(view, "#palette-play")
    assert has_element?(view, "#transport")

    hook(view, "play")
    refute_push_event(view, "play", _payload)
  end

  describe "instruments" do
    setup %{attrs: attrs} do
      flute = Part.new(73)
      piano = Part.grand(0)
      %{attrs: %{attrs | score: %{attrs.score | parts: [flute, piano]}}, flute: flute}
    end

    test "each part's instrument goes to the browser", %{conn: conn, attrs: attrs} do
      view = host(conn, attrs)

      assert has_element?(view, ~s(#transport[data-instruments*='"program":73']))
      assert has_element?(view, ~s(#transport[data-instruments*='"program":0']))
      assert has_element?(view, "#playback-instrument option[value=parts][selected]")
    end

    test "hear all parts as one instrument, and back to each part's own", %{
      conn: conn,
      attrs: attrs
    } do
      view = host(conn, attrs)

      hear_as(view, "40")
      refute has_element?(view, ~s(#transport[data-instruments*='"program":73']))
      assert has_element?(view, ~s(#transport[data-instruments*='"program":40']))
      refute_receive {:component_sent, _score_change}

      hear_as(view, "parts")
      assert has_element?(view, ~s(#transport[data-instruments*='"program":73']))
    end

    test "the table follows a re-instrumented part", %{conn: conn, attrs: attrs, flute: flute} do
      view = host(conn, attrs)
      [_flute, piano] = attrs.score.parts

      give(view, %{score: %{attrs.score | parts: [%{flute | instrument: 68}, piano]}})
      assert has_element?(view, ~s(#transport[data-instruments*='"program":68']))
    end

    test "a forged choice is ignored", %{conn: conn, attrs: attrs} do
      view = host(conn, attrs)

      hear_as(view, "200")
      hear_as(view, "x")
      assert has_element?(view, ~s(#transport[data-instruments*='"program":73']))
    end

    test "a fallback names its instrument", %{conn: conn, attrs: attrs} do
      view = host(conn, attrs)

      hook(view, "playback_state", %{"state" => "fallback", "program" => 73})
      assert_receive {:component_sent, {:editor, {:flash, :info, message}}}
      assert message =~ "Flute isn't available"

      hook(view, "playback_state", %{"state" => "fallback"})
      refute_receive {:component_sent, {:editor, {:flash, _kind, _message}}}
    end
  end

  test "before playing, Stop and Rewind take the playhead back to the start", %{
    conn: conn,
    attrs: attrs
  } do
    view = host(conn, attrs)

    for button <- ~w(#palette-stop #palette-rewind) do
      click(view, "#palette-skip-measure")
      assert has_element?(view, "#transport[data-play-start='3840']")
      click(view, button)
      assert has_element?(view, "#transport[data-play-start='0']")
    end

    refute_push_event(view, "stop", _payload)
    refute_push_event(view, "rewind", _payload)
    refute_receive {:component_sent, _anything}
  end

  test "Whole piece clears the selection", %{conn: conn, attrs: attrs, notes: [c, _second]} do
    view = host(conn, %{attrs | selection: MapSet.new([c.id])})
    click(view, "#play-whole-piece")

    assert_receive {:component_sent, {:editor, {:session, clear}}}
    assert clear.(Session.new(attrs.score, attrs.ctx)).selection == MapSet.new()
  end

  defp click(view, selector), do: view |> element(selector) |> render_click()

  # The page re-renders the transport with new inputs.
  defp give(view, changes) do
    send(view.pid, {:host_attrs, changes})
    render(view)
  end

  defp hear_as(view, value) do
    view |> element("#playback-instrument-form") |> render_change(%{"instrument" => value})
  end

  defp hook(view, event, params \\ %{}) do
    view |> element("#transport") |> render_hook(event, params)
  end

  defp host(conn, attrs) do
    session = %{"component" => Transport, "attrs" => attrs, "test_pid" => self()}
    {:ok, view, _html} = live_isolated(conn, ComponentHostLive, session: session)
    view
  end

  defp note(offset_in_score) do
    %Note{
      id: Ecto.UUID.generate(),
      staff: :treble,
      offset: rem(offset_in_score, 3840),
      value: :quarter,
      step: 28
    }
  end
end
