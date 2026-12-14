defmodule DrawMusicWeb.EditorPartsTest do
  @moduledoc """
  The parts dialog in the editor: Apply changes the score's parts,
  undoably; a change the notes don't fit is refused and the dialog stays.
  """
  use DrawMusicWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import DrawMusic.LibraryFixtures
  import DrawMusicWeb.EditorHelpers

  alias DrawMusic.Music.{Measure, Note, Part, Score}
  alias DrawMusicWeb.LibraryComponents

  setup :register_and_log_in_user

  setup %{scope: scope} do
    flute = Part.new(73)
    viola = Part.new(41)
    piano = Part.grand(0)
    %{scope: scope, flute: flute, viola: viola, piano: piano}
  end

  test "Apply changes the score's parts; Save then saves a new version", ctx do
    view = open(ctx, [ctx.flute, ctx.piano])

    choose(view, ctx.flute.id, "instrument", "41")
    view |> element("#parts-form") |> render_submit()

    refute has_element?(view, "#parts-dialog")
    assert [%Part{instrument: 41, layout: :alto}, _piano] = session_of(view).score.parts
    assert has_element?(view, "#save", "Save as new version")
  end

  test "undo brings back a removed part with its notes", ctx do
    low = %Note{
      id: Ecto.UUID.generate(),
      part_id: ctx.viola.id,
      staff: :alto,
      step: 28,
      value: :quarter,
      offset: 0
    }

    view = open(ctx, [ctx.flute, ctx.viola, ctx.piano], [low])

    view |> element("#part-#{ctx.viola.id}-remove") |> render_click()
    view |> element("#part-#{ctx.viola.id}-confirm-remove") |> render_click()
    view |> element("#parts-form") |> render_submit()
    assert length(session_of(view).score.parts) == 2

    view |> element("#palette-undo") |> render_click()

    assert length(session_of(view).score.parts) == 3
    assert has_element?(view, "#note-#{low.id}")
  end

  test "a re-instrument the notes don't fit is refused; the dialog stays", ctx do
    low = %Note{
      id: Ecto.UUID.generate(),
      part_id: ctx.piano.id,
      staff: :bass,
      step: 14,
      value: :quarter,
      offset: 0
    }

    view = open(ctx, [ctx.flute, ctx.piano], [low])

    choose(view, ctx.piano.id, "instrument", "40")
    view |> element("#parts-form") |> render_submit()

    assert has_element?(
             view,
             "#flash-error",
             "1 note would be outside its part's range, in bar 1"
           )

    assert has_element?(view, "#parts-dialog")
  end

  test "a lone piano part re-instrumented here is saved with its new instrument", ctx do
    view = open(ctx, [ctx.piano])

    choose(view, ctx.piano.id, "instrument", "6")
    view |> element("#parts-form") |> render_submit()
    view |> element("#save", "Save as new version") |> render_click()

    {to, _flash} = assert_redirect(view)
    {:ok, view, _html} = live(ctx.conn, to)
    assert [%Part{instrument: 6}] = session_of(view).score.parts
  end

  test "the header names the parts, in score order", ctx do
    view = open(ctx, [ctx.flute, ctx.viola, %{ctx.piano | name: "Piano"}])
    assert has_element?(view, "#version-arrangement", "For Flute, Viola and Piano")
  end

  test "after Undo, the header and playback have the part's instrument again", ctx do
    view = open(ctx, [ctx.piano])
    choose(view, ctx.piano.id, "instrument", "6")
    view |> element("#parts-form") |> render_submit()
    assert has_element?(view, "#version-arrangement", "For Harpsichord")
    assert has_element?(view, ~s(#transport[data-instruments*='"program":6']))

    view |> element("#palette-undo") |> render_click()

    assert has_element?(view, "#version-arrangement", "For Acoustic Grand Piano")
    assert has_element?(view, ~s(#transport[data-instruments*='"program":0']))
  end

  # A stored version with `parts` (and `notes` in its first bar), opened
  # in the editor with the parts dialog open.
  defp open(ctx, parts, notes \\ []) do
    score = %{Score.new() | parts: parts, measures: [%{Measure.new() | notes: notes}]}
    version = version_fixture(ctx.scope, version: %{score: score})
    path = LibraryComponents.version_path(version.key.composition.id, version.key, version)
    {:ok, view, _html} = live(ctx.conn, path)
    view |> element("#parts-button") |> render_click()
    view
  end

  defp choose(view, id, field, value) do
    view
    |> element("#parts-form")
    |> render_change(%{"_target" => ["parts", id, field], "parts" => %{id => %{field => value}}})
  end
end
