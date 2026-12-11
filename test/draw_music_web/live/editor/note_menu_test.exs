defmodule DrawMusicWeb.Editor.NoteMenuTest do
  use DrawMusicWeb.ConnCase, async: true

  import Phoenix.LiveViewTest

  alias DrawMusic.Music.{Context, Note, Part, Score, Session}
  alias DrawMusicWeb.ComponentHostLive
  alias DrawMusicWeb.Editor.NoteMenu
  alias DrawMusicWeb.EditorSupport.{ContextMenu, TempoTarget}

  setup :register_and_log_in_user

  @ctx %Context{}

  # C4 on beat 1 and E4 on beat 2 of the first bar.
  setup do
    c4 = %Note{id: Ecto.UUID.generate(), staff: :treble, offset: 0, value: :quarter, step: 28}
    e4 = %Note{id: Ecto.UUID.generate(), staff: :treble, offset: 960, value: :quarter, step: 30}
    [measure | rest] = Score.new(2).measures
    score = %Score{measures: [%{measure | notes: [c4, e4]} | rest]}
    %{score: score, c4: c4, e4: e4}
  end

  test "Put on the bass staff moves the notes there at their own pitch",
       %{conn: conn, score: score, c4: c4, e4: e4} do
    view = host(conn, score, selection_menu([c4.id, e4.id]))
    view |> element("#menu-staff-bass") |> render_click()

    assert_receive {:component_sent, {:editor, {:edit, fun}}}
    {:ok, moved} = Session.apply_edit(fun, score, @ctx)
    [bar | _rest] = moved.measures
    assert bar.notes |> Enum.map(&{&1.staff, &1.step}) |> Enum.sort() == [bass: 28, bass: 30]

    view = host(conn, score, menu_for(c4))
    assert has_element?(view, "#menu-staff-treble")
  end

  # A one-staff part's notes have nowhere else to go.
  test "a flute's notes get no staff items; a piano's do", %{conn: conn} do
    flute = Part.new(73)
    piano = Part.grand(0)

    a4 = %Note{
      id: Ecto.UUID.generate(),
      part_id: flute.id,
      staff: :treble,
      value: :quarter,
      step: 33
    }

    c4 = %Note{
      id: Ecto.UUID.generate(),
      part_id: piano.id,
      staff: :treble,
      value: :quarter,
      step: 28
    }

    [measure] = Score.new().measures
    score = %Score{parts: [flute, piano], measures: [%{measure | notes: [a4, c4]}]}

    for menu <- [menu_for(a4), selection_menu([a4.id])] do
      view = host(conn, score, menu)
      refute has_element?(view, "#menu-staff-treble")
      refute has_element?(view, "#menu-staff-bass")
    end

    for menu <- [menu_for(c4), selection_menu([a4.id, c4.id])] do
      assert has_element?(host(conn, score, menu), "#menu-staff-bass")
    end
  end

  test "an action reports its edit, then closes", %{conn: conn, score: score, e4: e4} do
    view = host(conn, score, menu_for(e4))
    view |> element("#menu-split") |> render_click()

    assert_receive {:component_sent, {:editor, {:edit, fun}}}
    assert_receive {:component_sent, {:editor, :close}}
    assert {:ok, %Score{} = split, _halves} = Session.apply_edit(fun, score, @ctx)
    assert length(note_ids(split)) == 3
  end

  test "Copy selects the menu's notes and copies them", %{conn: conn, score: score} = notes do
    ids = [notes.c4.id, notes.e4.id]
    view = host(conn, score, selection_menu(ids))
    view |> element("#menu-copy") |> render_click()

    assert_receive {:component_sent, {:editor, {:session, fun}}}
    assert_receive {:component_sent, {:editor, :close}}
    refute_received {:component_sent, {:editor, {:edit, _fun}}}

    copied = fun.(Session.new(score, @ctx))
    assert copied.selection == MapSet.new(ids)
    assert copied.clipboard
  end

  test "Cut copies, then deletes", %{conn: conn, score: score, c4: c4} = notes do
    view = host(conn, score, selection_menu([c4.id]))
    view |> element("#menu-cut") |> render_click()

    assert_receive {:component_sent, {:editor, {:session, _copy}}}
    assert_receive {:component_sent, {:editor, {:edit, delete}}}
    assert_receive {:component_sent, {:editor, :close}}
    assert {:ok, cut} = Session.apply_edit(delete, score, @ctx)
    assert note_ids(cut) == [notes.e4.id]
  end

  test "one note's menu copies too; Paste here pastes where it starts, once something is copied",
       %{conn: conn, score: score, c4: c4, e4: e4} do
    view = host(conn, score, menu_for(e4))
    assert has_element?(view, "#menu-copy")
    assert has_element?(view, "#menu-paste[disabled]")

    session = score |> Session.new(@ctx) |> Session.select([c4.id], false) |> Session.copy()
    view = host(conn, score, menu_for(e4), %{clipboard: session.clipboard, insert?: true})
    view |> element("#menu-paste") |> render_click()

    assert_receive {:component_sent, {:editor, {:edit, paste, :follow}}}
    assert_receive {:component_sent, {:editor, :close}}
    {:ok, pasted, _ids} = Session.apply_edit(paste, score, @ctx)
    [bar | _rest] = pasted.measures

    assert bar.notes |> Enum.map(&{&1.offset, &1.step}) |> Enum.sort() == [
             {0, 28},
             {960, 28},
             {1920, 30}
           ]
  end

  test "a selection gets transpose and reverse, not a note's actions",
       %{conn: conn, score: score, c4: c4, e4: e4} do
    view = host(conn, score, selection_menu([c4.id, e4.id]))

    assert has_element?(view, "#menu-reverse")
    assert has_element?(view, "#menu-transpose-octave-up")
    refute has_element?(view, "#menu-split")
  end

  test "Tempo change here… opens the tempo dialog where the note starts",
       %{conn: conn, score: score, e4: e4} do
    view = host(conn, score, menu_for(e4))
    view |> element("#menu-tempo") |> render_click()

    assert_receive {:component_sent, {:editor, {:open, {:tempo, %TempoTarget{} = target}}}}
    assert target.tick == 960
    assert target.id == nil
    refute_received {:component_sent, {:editor, :close}}
  end

  test "Esc or a click outside closes it", %{conn: conn, score: score, c4: c4} do
    view = host(conn, score, menu_for(c4))
    view |> element("#context-menu") |> render_keydown(%{"key" => "Escape"})

    assert_receive {:component_sent, {:editor, :close}}
  end

  describe "TempoTarget.at_event/3" do
    test "none on the opening beat, whose tempo is the settings'", %{score: score, c4: c4} do
      assert TempoTarget.at_event(score, @ctx, c4.id) == {:error, :opening_beat}
    end

    test "none for a note that isn't there", %{score: score} do
      assert TempoTarget.at_event(score, @ctx, Ecto.UUID.generate()) == {:error, :not_found}
    end
  end

  defp host(conn, score, menu, changes \\ %{}) do
    attrs = Map.merge(%{menu: menu, score: score, ctx: @ctx}, changes)
    session = %{"component" => NoteMenu, "attrs" => attrs, "test_pid" => self()}
    {:ok, view, _html} = live_isolated(conn, ComponentHostLive, session: session)
    view
  end

  defp menu_for(%Note{id: id}), do: %ContextMenu{id: id, ids: [id], kind: :note, x: 10, y: 10}

  defp note_ids(%Score{measures: measures}) do
    Enum.flat_map(measures, fn measure -> Enum.map(measure.notes, & &1.id) end)
  end

  defp selection_menu(ids) do
    %ContextMenu{id: hd(ids), ids: ids, kind: :selection, x: 10, y: 10}
  end
end
