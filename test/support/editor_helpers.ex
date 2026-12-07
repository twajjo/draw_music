defmodule DrawMusicWeb.EditorHelpers do
  @moduledoc """
  Helpers for editor LiveView tests: reading the editing session (to check
  where notes landed in time, which the DOM doesn't show) and counting
  elements.
  """

  import Phoenix.LiveViewTest

  alias DrawMusic.MusicHelpers

  @doc """
  Sends `event` from the score's hook to `Editor.ScoreCanvas`, which handles
  every event from the score.
  """
  def canvas_hook(view, event, params \\ %{}) do
    view |> element("#score-editor") |> render_hook(event, params)
  end

  @doc "How many elements in the rendered view match `selector`."
  def count(view, selector) do
    view |> render() |> LazyHTML.from_fragment() |> LazyHTML.query(selector) |> Enum.count()
  end

  @doc "All notes as `MusicHelpers.notes/1` tuples."
  def notes_of(view), do: MusicHelpers.notes(session_of(view).score)

  @doc """
  Places with the `place` hook event; `spn` like \"C4\". The staff is a
  key (`DrawMusic.Music.Staves.key/1`); one with no part, `\":bass\"`, is
  the first part's.
  """
  def place(view, measure, offset, spn, opts \\ []) do
    {step, alter} = MusicHelpers.pitch!(spn)

    params =
      %{
        "measure" => measure,
        "offset" => offset,
        "staff" => Keyword.get(opts, :staff, ":treble"),
        "step" => step
      }
      |> then(&if(Keyword.get(opts, :alter, false), do: Map.put(&1, "alter", alter), else: &1))

    canvas_hook(view, "place", params)
  end

  @doc "Puts the editor in `:insert` (the default) or `:overlay` placing mode."
  def placing_mode(view, mode) when mode in [:insert, :overlay] do
    insert? = has_element?(view, "#palette-insert[aria-pressed=true]")
    if insert? != (mode == :insert), do: view |> element("#palette-insert") |> render_click()
    view
  end

  @doc "The editor's `DrawMusic.Music.Session`."
  def session_of(view), do: :sys.get_state(view.pid).socket.assigns.session
end
