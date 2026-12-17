defmodule DrawMusicWeb.Editor.TransportBounds do
  @moduledoc """
  The transport's bounds and cursor (`DrawMusicWeb.Editor.Transport`), on
  its socket.

  The bounds (`DrawMusic.Music.PlayRange`) are the part of the piece Play,
  Loop, Rewind, Stop, the skips and ⏭ work in: the measures chosen in the
  From/To lists (which select them), else the selection's span, else the
  whole piece. The cursor is where in them Play starts; skips and ⏭ move
  it without touching the selection. A new selection, Stop, Rewind and the
  end of a span take it back to the start of the bounds.

  The socket's assigns used here: `:score`, `:ctx`, `:selection`,
  `:editor_mode`, `:measures` (the chosen measures, nil when none),
  `:range` (the bounds, nil in Edit mode) and `:cursor` (nil: the start).
  """

  import Phoenix.Component, only: [assign: 2, assign: 3]

  alias DrawMusic.Engraving.Engraved
  alias DrawMusic.Music.{PlayRange, Session}
  alias DrawMusicWeb.Editor.Intent
  alias Phoenix.LiveView.Socket

  @doc """
  The bounds, worked out in Play mode only (the controls and the playhead
  are Play mode's): a long score takes a moment to walk through.
  """
  @spec assign_range(Socket.t()) :: Socket.t()
  def assign_range(%Socket{assigns: %{editor_mode: :play} = assigns} = socket) do
    assign(socket, :range, range(assigns))
  end

  def assign_range(socket), do: assign(socket, :range, nil)

  @doc """
  From/To: measures `first` to `last` become the bounds, and the editor is
  asked to select them; the cursor goes back to their start.
  """
  @spec choose_measures(Socket.t(), pos_integer(), pos_integer()) :: Socket.t()
  def choose_measures(socket, first, last) do
    %{score: score, ctx: ctx} = socket.assigns
    range = PlayRange.measures(score, ctx, first, last)
    ids = PlayRange.ids(range, score, ctx)
    Intent.notify({:session, &Session.select(&1, ids, false)})

    socket
    |> assign(measures: %{first: range.first, last: range.last, ids: MapSet.new(ids)})
    |> assign(:cursor, nil)
  end

  @doc "A measure number from the From/To lists; anything but a positive integer is `:error`."
  @spec parse_measure(term()) :: {:ok, pos_integer()} | :error
  def parse_measure(value) do
    case Integer.parse(to_string(value)) do
      {number, ""} when number > 0 -> {:ok, number}
      _invalid -> :error
    end
  end

  @doc """
  Whether the selection changed, which sets new bounds (the transport also
  drops a paused span then); the first inputs have nothing to compare.
  """
  @spec reselected?(map(), map()) :: boolean()
  def reselected?(%{selection: old}, %{selection: new}), do: old != new
  def reselected?(_first, _new), do: false

  @doc "The cursor back to the start of the bounds, when they changed."
  @spec reset_cursor(Socket.t(), boolean()) :: Socket.t()
  def reset_cursor(socket, true = _bounds_changed?), do: to_start(socket)
  def reset_cursor(socket, false), do: socket

  @doc """
  Before playing, a skip moves the cursor to the next (or, `back?`, this
  or the previous) of `starts`, inside the bounds.
  """
  @spec skip_cursor(Socket.t(), [non_neg_integer()], boolean()) :: Socket.t()
  def skip_cursor(
        %Socket{assigns: %{range: %PlayRange{} = range, cursor: cursor}} = socket,
        starts,
        back?
      ) do
    case PlayRange.skip(range, starts, PlayRange.start(range, cursor), back?) do
      nil -> socket
      tick -> assign(socket, :cursor, tick)
    end
  end

  def skip_cursor(socket, _starts, _back?), do: socket

  @doc ~s{Where the measures ("measure") or lines of music ("line") start, in ticks.}
  @spec skip_points(Engraved.t(), String.t()) :: [non_neg_integer()]
  def skip_points(engraved, "measure"), do: Engraved.measure_starts(engraved)
  def skip_points(engraved, "line"), do: Engraved.line_starts(engraved)

  @doc "The cursor at the end of the bounds (⏭, not playing)."
  @spec to_end(Socket.t()) :: Socket.t()
  def to_end(%Socket{assigns: %{range: %PlayRange{to: to}}} = socket) do
    assign(socket, :cursor, to)
  end

  @doc "The cursor back to the start of the bounds (Stop, Rewind, a span's end)."
  @spec to_start(Socket.t()) :: Socket.t()
  def to_start(socket), do: assign(socket, :cursor, nil)

  @doc """
  Whole piece: the chosen measures dropped and the editor asked to clear
  the selection, so the bounds are measures 1 to the end; the cursor goes
  back to their start.
  """
  @spec whole_piece(Socket.t()) :: Socket.t()
  def whole_piece(socket) do
    Intent.notify({:session, &Session.clear_selection/1})
    assign(socket, measures: nil, cursor: nil)
  end

  # The chosen measures while they are still what is selected; otherwise
  # the selection's span (the whole piece with nothing selected).
  defp range(%{measures: %{ids: ids} = measures, selection: ids, score: score, ctx: ctx}) do
    PlayRange.measures(score, ctx, measures.first, measures.last)
  end

  defp range(%{score: score, ctx: ctx, selection: selection}) do
    PlayRange.of_selection(score, ctx, selection)
  end
end
