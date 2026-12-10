defmodule DrawMusicWeb.EditorSettingsTest do
  use DrawMusicWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import DrawMusic.LibraryFixtures
  import DrawMusicWeb.EditorHelpers

  alias DrawMusic.Library
  alias DrawMusic.Library.Arrangement
  alias DrawMusic.Music.{Part, Score}
  alias DrawMusicWeb.LibraryComponents

  setup :register_and_log_in_user

  @settings %{
    "key" => "c-major",
    "time_num" => "4",
    "time_den" => "4",
    "time_symbol" => "none",
    "tempo_bpm" => "100",
    "tempo_marking" => "Moderato",
    "tempo_text" => "Moderato",
    "pickup_beats" => "0",
    "instrument" => "0"
  }

  test "a new time signature re-flows the notes into the new bars, undoably", %{conn: conn} do
    view = draft(conn)
    view |> element("#palette-half") |> render_click()
    place(view, 0, 1920, "G4")

    apply_settings(view, %{"time_num" => "3"})
    assert notes_of(view) == [{0, 1920, "G4", :quarter, 0}, {1, 0, "G4", :quarter, 0}]

    view |> element("#palette-undo") |> render_click()
    assert notes_of(view) == [{0, 1920, "G4", :half, 0}]
  end

  test "on the draft, a key change transposes in place", %{conn: conn} do
    view = draft(conn)
    view |> element("#palette-quarter") |> render_click()
    place(view, 0, 0, "C4")

    apply_settings(view, %{"key" => "g-major"})
    assert has_element?(view, "#transpose-dialog")
    view |> element("#transpose-nearest") |> render_click()

    assert notes_of(view) == [{0, 0, "G3", :quarter, 0}]
    assert session_of(view).ctx.sf == 1
    assert has_element?(view, "#dirty-marker")
  end

  test "on a saved version, a key change saves a new version in that key", %{
    conn: conn,
    scope: scope
  } do
    version = version_fixture(scope)

    {:ok, view, _html} =
      live(conn, LibraryComponents.version_path(version.key.composition.id, version.key, 1))

    apply_settings(view, %{"key" => "g-major"})

    view |> element("#transpose-up") |> render_click()

    {to, _flash} = assert_redirect(view)
    assert to =~ ~r{/g-major/v/1$}
  end

  test "a key change keeps the score's parts", %{conn: conn, scope: scope} do
    parts = [Part.new(73), Part.grand(0)]
    version = version_fixture(scope, version: %{score: %{Score.new() | parts: parts}})
    composition_id = version.key.composition.id

    {:ok, view, _html} =
      live(conn, LibraryComponents.version_path(composition_id, version.key, 1))

    apply_settings(view, %{"key" => "g-major", "instrument" => "73"})
    view |> element("#transpose-up") |> render_click()

    slug = Arrangement.slug_for(parts)
    {to, _flash} = assert_redirect(view)
    assert to =~ "/g-major/#{slug}/v/1"

    saved = Library.get_version_by_number!(scope, composition_id, {1, :major}, slug, 1)
    assert Part.signature(saved.score.parts) == Part.signature(parts)
  end

  test "a score of several parts keeps its instruments when one is chosen in settings", %{
    conn: conn,
    scope: scope
  } do
    parts = [Part.new(73), Part.grand(0)]
    version = version_fixture(scope, version: %{score: %{Score.new() | parts: parts}})

    {:ok, view, _html} =
      live(conn, LibraryComponents.version_path(version.key.composition.id, version.key, 1))

    apply_settings(view, %{"instrument" => "40"})

    assert has_element?(view, "#version-instrument", "For Flute")
    assert render(view) =~ "Each part has its own instrument"
    refute has_element?(view, "#dirty-marker")
  end

  test "a pickup as long as a bar is refused", %{conn: conn} do
    view = draft(conn)
    apply_settings(view, %{"pickup_beats" => "4"})

    assert has_element?(view, "#settings-form", "must be shorter than a full measure")
    assert session_of(view).ctx.pickup_ticks == 0
  end

  test "changing only the tempo marking counts as unsaved", %{conn: conn} do
    view = draft(conn)
    apply_settings(view, %{"tempo_marking" => "Adagio", "tempo_text" => "Adagio"})
    assert has_element?(view, "#dirty-marker")
  end

  test "the pickup bar can't be deleted", %{conn: conn} do
    view = draft(conn)
    apply_settings(view, %{"pickup_beats" => "1"})
    view |> element("#measure-0-delete") |> render_click()
    assert has_element?(view, "#flash-error", "Remove the pickup in the score settings first")
  end

  describe "instrument" do
    test "the settings form offers instruments grouped by family", %{conn: conn} do
      view = draft(conn)
      view |> element("#settings-button") |> render_click()

      assert has_element?(view, "#settings-instrument optgroup[label='Pipe']")
      assert has_element?(view, "#settings-instrument option[value='73']")
    end

    test "a new instrument is a new arrangement: Save saves it as a new version",
         %{conn: conn, scope: scope} do
      version = version_fixture(scope)

      {:ok, view, _html} =
        live(conn, LibraryComponents.version_path(version.key.composition.id, version.key, 1))

      assert has_element?(view, "#version-instrument", "For Acoustic Grand Piano")
      apply_settings(view, %{"instrument" => "73"})
      assert has_element?(view, "#dirty-marker")
      assert has_element?(view, "#version-instrument", "For Flute")
      view |> element("#save", "Save as new version") |> render_click()

      {to, _flash} = assert_redirect(view)
      assert to =~ ~r{/flute/v/1$}
      assert Library.get_version!(scope, version.id).instrument == 0

      flute =
        Library.get_version_by_number!(scope, version.key.composition.id, {0, :major}, "flute", 1)

      assert [%{instrument: 73}] = flute.score.parts
    end

    test "an instrument outside 0..127 is refused", %{conn: conn} do
      view = draft(conn)
      view |> element("#settings-button") |> render_click()

      # Not one of the select's options, so submitted past the form's checks.
      view
      |> element("#settings-form")
      |> render_submit(%{"settings" => Map.put(@settings, "instrument", "128")})

      assert has_element?(view, "#settings-form", "must be less than or equal to 127")
      assert :sys.get_state(view.pid).socket.assigns.extras.instrument == 0
    end

    test "playback follows the version's new instrument", %{conn: conn} do
      view = draft(conn)
      apply_settings(view, %{"instrument" => "73"})

      assert has_element?(view, ~s(#transport[data-instrument*='"program":73']))
    end
  end

  test "a tempo change is saved with the version", %{conn: conn, scope: scope} do
    version = version_fixture(scope)

    {:ok, view, _html} =
      live(conn, LibraryComponents.version_path(version.key.composition.id, version.key, 1))

    apply_settings(view, %{
      "tempo_bpm" => "90",
      "tempo_marking" => "Andante",
      "tempo_text" => "Andante"
    })

    view |> element("#save") |> render_click()

    saved = Library.get_version!(scope, version.id)
    assert {saved.tempo_bpm, saved.tempo_text} == {90, "Andante"}
  end

  test "the palette's Beat sign follows the meter: a dotted quarter in 6/8", %{conn: conn} do
    view = draft(conn)
    assert has_element?(view, "#palette-beat[data-value=quarter][data-dots='0']")

    apply_settings(view, %{"time_num" => "6", "time_den" => "8"})

    assert has_element?(view, "#palette-beat[data-value=quarter][data-dots='1']")
  end

  # A marking is chosen first: its words are then the ones that can be printed.
  defp apply_settings(view, changes) do
    settings = Map.merge(@settings, changes)
    view |> element("#settings-button") |> render_click()

    view
    |> form("#settings-form", settings: Map.take(settings, ["tempo_marking"]))
    |> render_change()

    view |> form("#settings-form", settings: settings) |> render_submit()
  end

  defp draft(conn) do
    {:ok, view, _html} = live(conn, ~p"/")
    placing_mode(view, :overlay)
  end
end
