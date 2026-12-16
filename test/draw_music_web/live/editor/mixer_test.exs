defmodule DrawMusicWeb.Editor.MixerTest do
  @moduledoc """
  The Mixer in the editor: M, S, the slider and Hear as change how each
  part is heard (the transport's `data-instruments`), and the Mixer is
  there only in Play mode.
  """
  use DrawMusicWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import DrawMusic.LibraryFixtures
  import DrawMusicWeb.EditorHelpers, only: [session_of: 1]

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

  describe "Hear as" do
    test "a part's Hear as changes only its sound, until Its own", ctx do
      view = open(ctx)

      hear_as(view, ctx.flute, "40")
      assert sound(view, ctx.flute)["source"]["program"] == 40
      assert sound(view, ctx.piano)["source"]["program"] == 0

      assert has_element?(
               view,
               "#mixer-part-#{ctx.flute.id}-hear-as option[value='40'][selected]"
             )

      hear_as(view, ctx.flute, "own")
      assert sound(view, ctx.flute)["source"]["program"] == 73
    end

    test "the All parts row sets every part, and back to each one's own", ctx do
      view = open(ctx)
      assert has_element?(view, "#mixer-all-hear-as option[value=own][selected]")

      hear_as(view, "all", "40")
      assert sound(view, ctx.flute)["source"]["program"] == 40
      assert sound(view, ctx.piano)["source"]["program"] == 40

      assert has_element?(
               view,
               "#mixer-part-#{ctx.piano.id}-hear-as option[value='40'][selected]"
             )

      assert has_element?(view, "#mixer-all-hear-as option[value='40'][selected]")

      hear_as(view, "all", "own")
      assert sound(view, ctx.flute)["source"]["program"] == 73
      assert sound(view, ctx.piano)["source"]["program"] == 0
    end

    test "picking a part's own instrument by name is Its own", ctx do
      view = open(ctx)

      hear_as(view, ctx.flute, "40")
      hear_as(view, ctx.flute, "73")

      assert has_element?(view, "#mixer-part-#{ctx.flute.id}-hear-as option[value=own][selected]")
      assert has_element?(view, "#mixer-all-hear-as option[value=own][selected]")
    end

    # The picker under the transport is the All parts setting, always in
    # view: the two show and set the same thing.
    test "the picker in view sets every part, as the All parts row does", ctx do
      view = open(ctx)
      assert has_element?(view, "#mixer-hear-as-picker option[value=own][selected]")
      assert has_element?(view, "#mixer-hear-as-picker input[name='mix[part]'][value=all]")

      hear_as(view, "picker", "40")
      assert sound(view, ctx.flute)["source"]["program"] == 40
      assert sound(view, ctx.piano)["source"]["program"] == 40
      assert has_element?(view, "#mixer-all-hear-as option[value='40'][selected]")

      hear_as(view, ctx.piano, "own")
      assert has_element?(view, "#mixer-hear-as-picker option[value=mixed][selected]")

      hear_as(view, "picker", "own")
      assert sound(view, ctx.flute)["source"]["program"] == 73
      assert has_element?(view, "#mixer-all-hear-as option[value=own][selected]")
    end

    test "one part changed afterwards: the All parts row shows Mixed", ctx do
      view = open(ctx)

      hear_as(view, "all", "40")
      hear_as(view, ctx.piano, "own")

      assert has_element?(view, "#mixer-all-hear-as option[value=mixed][selected]")
    end

    test "it is for listening only: the piece is unchanged", ctx do
      view = open(ctx)

      hear_as(view, "all", "40")

      assert Enum.map(session_of(view).score.parts, & &1.instrument) == [73, 0]
      refute has_element?(view, "#dirty-marker")
      assert has_element?(view, "#version-arrangement", "For Flute")
    end

    test "it lasts through Edit mode and back", ctx do
      view = open(ctx)

      hear_as(view, ctx.flute, "40")
      view |> element("#palette-mode-edit") |> render_click()
      view |> element("#palette-mode-play") |> render_click()

      assert has_element?(
               view,
               "#mixer-part-#{ctx.flute.id}-hear-as option[value='40'][selected]"
             )

      assert sound(view, ctx.flute)["source"]["program"] == 40
    end

    # The engine keeps a part's instrument until the next Play, so a new
    # one stops playback, as the old "Hear all parts as" did.
    test "a new instrument while playing stops, for the next Play to use it", ctx do
      view = open(ctx)
      view |> element("#palette-play") |> render_click()
      assert_push_event(view, "play", %{})

      hear_as(view, ctx.flute, "40")

      assert_push_event(view, "stop", %{})
      assert has_element?(view, "#palette-play", "Play")
    end

    test "nonsense changes nothing", ctx do
      view = open(ctx)

      hear_as(view, ctx.flute, "128")
      hear_as(view, ctx.flute, "x")
      hear_as(view, ctx.flute, "mixed")
      hear_as(view, ctx.flute, %{"part" => Ecto.UUID.generate(), "hear_as" => "40"})
      hear_as(view, ctx.flute, %{"part" => ctx.flute.id, "hear_as" => ["40"]})

      assert sound(view, ctx.flute)["source"]["program"] == 73
    end
  end

  defp click(view, part, switch) do
    view |> element("#mixer-part-#{part.id}-#{switch}") |> render_click()
  end

  # Picks `value` in the Hear as menu of `part`, of the All parts row
  # ("all") or of the picker in view ("picker"); a map is sent as the
  # form's params as they are.
  defp hear_as(view, "all", value) do
    view
    |> element("#mixer-all-hear-as")
    |> render_change(%{"mix" => %{"part" => "all", "hear_as" => value}})
  end

  defp hear_as(view, "picker", value) do
    view
    |> element("#mixer-hear-as-picker")
    |> render_change(%{"mix" => %{"part" => "all", "hear_as" => value}})
  end

  defp hear_as(view, part, %{} = params) do
    view |> element("#mixer-part-#{part.id}-hear-as") |> render_change(%{"mix" => params})
  end

  defp hear_as(view, part, value) do
    hear_as(view, part, %{"part" => part.id, "hear_as" => value})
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
