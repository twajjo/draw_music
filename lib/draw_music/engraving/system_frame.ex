defmodule DrawMusic.Engraving.SystemFrame do
  @moduledoc """
  The frame of a system that the music sits in: its staff lines, the bar
  line after each measure (a thin-thick final bar after the last), and the
  width the brace takes at its left. Positions are in staff spaces, y down
  from the system's first staff's top line, the staves where the
  `DrawMusic.Engraving.StaffStack` puts them (`DrawMusic.Engraving.Layout`).
  """

  alias DrawMusic.Engraving.{Line, MeasureGeometry, Smufl, Staff, StaffStack}

  @doc "A bar line at `x`, `thickness` thick, from `y1` down to `y2`."
  @spec barline(number(), number(), {number(), number()}) :: Line.t()
  def barline(x, thickness, {y1, y2}) do
    %Line{role: :barline, x1: x, y1: y1, x2: x, y2: y2, thickness: thickness}
  end

  @doc """
  The bar lines after the measures laid out as `geoms`: a thin one after
  each measure, a thin-thick final bar after the last (index `last`). Each
  runs through one part's staves of `staff_stack`, breaking between parts.
  """
  @spec barlines([MeasureGeometry.t()], non_neg_integer(), StaffStack.t()) :: [Line.t()]
  def barlines(geoms, last, staff_stack) do
    spans = StaffStack.part_spans(staff_stack)
    for geom <- geoms, span <- spans, line <- barline_items(geom, last, span), do: line
  end

  @doc """
  The width of the brace drawn at the system's left (staff spaces). The
  brace glyph is one staff tall; it is stretched to span the grand staff.
  """
  @spec brace_width() :: float()
  def brace_width, do: Smufl.width(:brace) * Staff.bottom() / Staff.height()

  @doc "The staff lines of every staff in `staff_stack`, from `x1` to `x2`."
  @spec staff_lines(number(), number(), StaffStack.t()) :: [Line.t()]
  def staff_lines(x1, x2, staff_stack) do
    thickness = Smufl.default("staffLineThickness")

    for place <- staff_stack, line <- 0..Staff.height() do
      y = place.top + line
      %Line{role: :staff, x1: x1, y1: y, x2: x2, y2: y, thickness: thickness}
    end
  end

  defp barline_items(%MeasureGeometry{index: last} = geom, last, span) do
    thin = Smufl.default("thinBarlineThickness")
    thick = Smufl.default("thickBarlineThickness")
    separation = Smufl.default("thinThickBarlineSeparation")
    right = geom.x + geom.width

    [
      barline(right - thick - separation - thin / 2, thin, span),
      barline(right - thick / 2, thick, span)
    ]
  end

  defp barline_items(geom, _last, span) do
    thin = Smufl.default("thinBarlineThickness")
    [barline(geom.x + geom.width - thin / 2, thin, span)]
  end
end
