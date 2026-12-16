defmodule DrawMusicWeb.Editor.MixerTest do
  @moduledoc """
  The Mixer in the editor: M, S and the slider change how each part is
  heard in Play (the transport's `data-instruments`), and the Mixer is
  there only in Play mode.
  """
  use DrawMusicWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import DrawMusic.LibraryFixtures

  alias DrawMusic.Music.{Measure, Note, Part, Score}
  alias DrawMusicWeb.LibraryComponents

  setup :register_and_log_in_user

  setup %{scope: scope} do
    %{scope: scope, flute: Part.new(73), piano: Part.grand(0)}
  end

  test "the Mixer lists each part, in Play mode only", ctx do
    view = open(ctx)
    assert has_element?(view, "#mixer-part-#{ctx.flute.id}", "Flute")
    assert has_element?(view, "#mixer-part-#{ctx.piano.id}", "Acoustic Grand Piano")

    view |> element("#palette-mode-edit") |> render_click()
    refute has_element?(view, "#mixer")
  end

  test "M mutes a part, and again unmutes it", ctx do
    view = open(ctx)

    click(view, ctx.flute, "mute")
    assert sound(view, ctx.flute)["audible"] == false
    assert sound(view, ctx.piano)["audible"] == true
    assert has_element?(view, "#mixer-part-#{ctx.flute.id}-mute[aria-pressed='true']")

    click(view, ctx.flute, "mute")
    assert sound(view, ctx.flute)["audible"] == true
  end

  test "S solos a part: the others go quiet", ctx do
    view = open(ctx)

    click(view, ctx.piano, "solo")
    assert sound(view, ctx.flute)["audible"] == false
    assert sound(view, ctx.piano)["audible"] == true
  end

  test "the slider sets a part's volume", ctx do
    view = open(ctx)

    view
    |> element("#mixer-part-#{ctx.flute.id}-volume")
    |> render_change(%{"mix" => %{"part" => ctx.flute.id, "volume_percent" => "35"}})

    assert sound(view, ctx.flute)["volume_percent"] == 35
    assert sound(view, ctx.piano)["volume_percent"] == 100
  end

  test "mixing while playing keeps playing", ctx do
    view = open(ctx)
    view |> element("#palette-play") |> render_click()
    assert_push_event(view, "play", %{})

    click(view, ctx.flute, "mute")

    assert has_element?(view, "#palette-play", "Pause")
    refute_push_event(view, "stop", %{})
  end

  test "a volume out of bounds is held to them; nonsense changes nothing", ctx do
    view = open(ctx)

    set_volume(view, ctx.flute, %{"part" => ctx.flute.id, "volume_percent" => "150"})
    assert sound(view, ctx.flute)["volume_percent"] == 100

    set_volume(view, ctx.flute, %{"part" => ctx.flute.id, "volume_percent" => "-5"})
    assert sound(view, ctx.flute)["volume_percent"] == 0

    set_volume(view, ctx.flute, %{"part" => ctx.flute.id, "volume_percent" => "loud"})
    set_volume(view, ctx.flute, %{"part" => Ecto.UUID.generate(), "volume_percent" => "20"})
    set_volume(view, ctx.flute, %{"part" => ctx.flute.id, "volume_percent" => ["20"]})
    assert sound(view, ctx.flute)["volume_percent"] == 0
  end

  # The mix remembers a part while the editor is open: brought back by Undo
  # (with the same id), it has its solo again, whether or not the Mixer was
  # touched while it was gone.
  test "a part brought back by Undo has its solo again", ctx do
    view = open(ctx)
    click(view, ctx.flute, "solo")

    remove_part(view, ctx.flute)
    view |> element("#palette-mode-play") |> render_click()
    click(view, ctx.piano, "mute")
    click(view, ctx.piano, "mute")
    assert sound(view, ctx.piano)["audible"] == true

    view |> element("#palette-mode-edit") |> render_click()
    view |> element("#palette-undo") |> render_click()
    view |> element("#palette-mode-play") |> render_click()

    assert sound(view, ctx.flute)["audible"] == true
    assert sound(view, ctx.piano)["audible"] == false
  end

  test "a removed part's solo silences no one", ctx do
    view = open(ctx)
    click(view, ctx.flute, "solo")

    remove_part(view, ctx.flute)
    view |> element("#palette-mode-play") |> render_click()

    assert sound(view, ctx.piano)["audible"] == true
  end

  defp click(view, part, switch) do
    view |> element("#mixer-part-#{part.id}-#{switch}") |> render_click()
  end

  defp open(ctx) do
    # A flute note, so there is something to play.
    note = %Note{
      id: Ecto.UUID.generate(),
      part_id: ctx.flute.id,
      staff: :treble,
      voice: 1,
      offset: 0,
      value: :whole,
      step: 35
    }

    score = %{
      Score.new()
      | parts: [ctx.flute, ctx.piano],
        measures: [%{Measure.new() | notes: [note]}]
    }

    version = version_fixture(ctx.scope, version: %{score: score})
    path = LibraryComponents.version_path(version.key.composition.id, version.key, version)
    {:ok, view, _html} = live(ctx.conn, path)
    view |> element("#palette-mode-play") |> render_click()
    view
  end

  # In Edit mode, removes `part` in the parts dialog (it has notes, so the
  # removal is confirmed) and applies.
  defp remove_part(view, part) do
    view |> element("#palette-mode-edit") |> render_click()
    view |> element("#parts-button") |> render_click()
    view |> element("#part-#{part.id}-remove") |> render_click()

    if has_element?(view, "#part-#{part.id}-confirm-remove") do
      view |> element("#part-#{part.id}-confirm-remove") |> render_click()
    end

    view |> element("#parts-form") |> render_submit()
  end

  defp set_volume(view, part, params) do
    view
    |> element("#mixer-part-#{part.id}-volume")
    |> render_change(%{"mix" => params})
  end

  # The part's entry in the transport's table, as the browser reads it.
  defp sound(view, part) do
    [instruments] =
      view
      |> render()
      |> LazyHTML.from_fragment()
      |> LazyHTML.query("#transport")
      |> LazyHTML.attribute("data-instruments")

    instruments
    |> Jason.decode!()
    |> get_in(["parts", part.id])
  end
end
