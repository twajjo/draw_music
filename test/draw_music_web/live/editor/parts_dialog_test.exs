defmodule DrawMusicWeb.Editor.PartsDialogTest do
  use DrawMusicWeb.ConnCase, async: true

  import Phoenix.LiveViewTest

  alias DrawMusic.Music.Part
  alias DrawMusicWeb.ComponentHostLive
  alias DrawMusicWeb.Editor.PartsDialog

  setup :register_and_log_in_user

  setup %{conn: conn} do
    flute = Part.new(73)
    viola = Part.new(41)
    piano = Part.grand(0)

    %{
      conn: conn,
      flute: flute,
      viola: viola,
      piano: piano,
      view: host(conn, %{parts: [flute, viola, piano], sounding: MapSet.new([viola.id])})
    }
  end

  test "lists the parts top to bottom", ctx do
    rows = ctx.view |> render() |> LazyHTML.from_fragment() |> LazyHTML.query("[data-part]")

    assert LazyHTML.attribute(rows, "data-part") == [ctx.flute.id, ctx.viola.id, ctx.piano.id]
  end

  test "Add appends a part", ctx do
    ctx.view |> element("#parts-add") |> render_click()

    assert ctx.view
           |> render()
           |> LazyHTML.from_fragment()
           |> LazyHTML.query("[data-part]")
           |> Enum.count() == 4
  end

  test "Apply reports the parts, in their new order", ctx do
    ctx.view |> element("#part-#{ctx.piano.id}-up") |> render_click()
    ctx.view |> element("#parts-form") |> render_submit()

    assert_receive {:component_sent, {:editor, {:parts, parts}}}
    assert Enum.map(parts, & &1.id) == [ctx.flute.id, ctx.piano.id, ctx.viola.id]
  end

  test "a new instrument fills in its name", ctx do
    ctx.view
    |> element("#parts-form")
    |> render_change(%{
      "_target" => ["parts", ctx.flute.id, "instrument"],
      "parts" => %{ctx.flute.id => %{"instrument" => "68"}}
    })

    assert has_element?(ctx.view, "#part-#{ctx.flute.id}-name[value='Oboe']")
  end

  test "removing a part with notes asks first", ctx do
    ctx.view |> element("#part-#{ctx.viola.id}-remove") |> render_click()

    assert has_element?(ctx.view, "#part-#{ctx.viola.id}-confirm", "Remove Viola and its notes?")
    ctx.view |> element("#part-#{ctx.viola.id}-confirm-remove") |> render_click()
    refute has_element?(ctx.view, "#part-#{ctx.viola.id}")
  end

  test "the last part can't be removed", %{conn: conn, flute: flute} do
    view = host(conn, %{parts: [flute], sounding: MapSet.new()})

    assert has_element?(view, "#part-#{flute.id}-remove[disabled]")
  end

  test "Cancel reports close", ctx do
    ctx.view |> element("#parts-cancel") |> render_click()

    assert_receive {:component_sent, {:editor, :close}}
  end

  test "a move or remove without a part changes nothing" do
    socket = %Phoenix.LiveView.Socket{assigns: %{__changed__: %{}, draft: :draft}}

    for event <- ["move", "remove"] do
      assert {:noreply, ^socket} = PartsDialog.handle_event(event, %{}, socket)
    end
  end

  test "needs the parts", %{conn: conn} do
    assert_raise ArgumentError, ~r/PartsDialog needs/, fn -> host(conn, %{}) end
  end

  defp host(conn, attrs) do
    session = %{"component" => PartsDialog, "attrs" => attrs, "test_pid" => self()}
    {:ok, view, _html} = live_isolated(conn, ComponentHostLive, session: session)
    view
  end
end
