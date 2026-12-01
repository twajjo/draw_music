defmodule DrawMusic.Engraving.SystemFrame do
  @moduledoc """
  The frame of a system that the music sits in: its staff lines, the bar
  line after each measure (a thin-thick final bar after the last), and the
  width the brace takes at its left. Positions are in staff spaces, y down
  from the system's treble top line (`DrawMusic.Engraving.Layout`).
  """

  alias DrawMusic.Engraving.{Line, MeasureGeometry, Smufl, Staff}

  @doc "A bar line at `x`, `thickness` thick, through the system's staves."
  @spec barline(number(), number()) :: Line.t()
  def barline(x, thickness) do
    %Line{role: :barline, x1: x, y1: 0, x2: x, y2: Staff.bottom(), thickness: thickness}
  end

  @doc """
  The bar lines after the measures laid out as `geoms`: a thin one after
  each measure, a thin-thick final bar after the last (index `last`).
  """
  @spec barlines([MeasureGeometry.t()], non_neg_integer()) :: [Line.t()]
  def barlines(geoms, last), do: Enum.flat_map(geoms, &barline_items(&1, last))

  @doc """
  The width of the brace drawn at the system's left (staff spaces). The
  brace glyph is one staff tall; it is stretched to span the grand staff.
  """
  @spec brace_width() :: float()
  def brace_width, do: Smufl.width(:brace) * Staff.bottom() / Staff.height()

  @doc "The staff lines of the system, from `x1` to `x2`."
  @spec staff_lines(number(), number()) :: [Line.t()]
  def staff_lines(x1, x2) do
    thickness = Smufl.default("staffLineThickness")

    for staff <- [:treble, :bass], line <- 0..Staff.height() do
      y = Staff.top(staff) + line
      %Line{role: :staff, x1: x1, y1: y, x2: x2, y2: y, thickness: thickness}
    end
  end

  defp barline_items(%MeasureGeometry{index: last} = geom, last) do
    thin = Smufl.default("thinBarlineThickness")
    thick = Smufl.default("thickBarlineThickness")
    separation = Smufl.default("thinThickBarlineSeparation")
    right = geom.x + geom.width

    [
      barline(right - thick - separation - thin / 2, thin),
      barline(right - thick / 2, thick)
    ]
  end

  defp barline_items(geom, _last) do
    thin = Smufl.default("thinBarlineThickness")
    [barline(geom.x + geom.width - thin / 2, thin)]
  end
end
