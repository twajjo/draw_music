defmodule DrawMusic.Engraving.SystemStart do
  @moduledoc """
  The left edge of a system, before its staff lines begin (`line_x`).

  A one-part score starts as published solo music does. A grand staff has
  a brace and an opening bar line through both staves. A single staff has
  neither.

  With several parts, from left to right:
  - each part's name, centred on its staves: the full name on the first
    system, the short name (or the name, if it has none) after;
  - a brace for each grand-staff part;
  - the bracket joining all the parts;
  - the opening bar line through every staff.

  Positions are in staff spaces, y down from the system's first staff's top
  line (`DrawMusic.Engraving.StaffStack`).
  """

  alias DrawMusic.Engraving.{
    Brace,
    Glyph,
    Item,
    Line,
    PartName,
    Smufl,
    Staff,
    StaffStack,
    SystemFrame
  }

  alias DrawMusic.Music.Part

  # Horizontal gaps, in staff spaces: after the names, after the braces,
  # and between the bracket and the opening bar line.
  @name_gap 1.0
  @brace_gap 0.3
  @bracket_gap 0.4

  @enforce_keys [:items, :line_x]
  defstruct [:items, :line_x]

  @type t :: %__MODULE__{items: [Item.t() | PartName.t()], line_x: number()}

  @doc """
  The start of a system of `staff_stack`, the staves of `parts` (in score
  order); `first?` for the score's first system.
  """
  @spec new(StaffStack.t(), [Part.t()], boolean()) :: t()
  def new(staff_stack, parts, first?) do
    case StaffStack.parts(staff_stack) do
      [{_part_id, span}] -> one_part(span)
      spans -> ensemble(spans, parts, first?, StaffStack.bottom(staff_stack))
    end
  end

  # The brace glyph is one staff tall; it is stretched to span a grand staff.
  defp brace_width, do: Smufl.width(:brace) * Staff.bottom() / Staff.height()

  defp braced?({top, bottom}), do: bottom - top > Staff.height()

  defp ensemble(spans, parts, first?, bottom) do
    by_id = Map.new(parts, &{&1.id, &1})
    texts = for {part_id, _span} <- spans, do: name(Map.get(by_id, part_id), first?)
    names_end = texts |> Enum.map(&PartName.width/1) |> Enum.max()

    brace_x = names_end + @name_gap
    braced = for {_part_id, span} <- spans, braced?(span), do: span
    bracket_x = brace_x + braces_width(braced)
    thickness = Smufl.default("bracketThickness")
    line_x = bracket_x + thickness + @bracket_gap

    names =
      for {text, {_part_id, {top, part_bottom}}} <- Enum.zip(texts, spans) do
        %PartName{text: text, x: names_end, y: (top + part_bottom) / 2}
      end

    braces = for {top, part_bottom} <- braced, do: %Brace{x: brace_x, y1: top, y2: part_bottom}

    %__MODULE__{
      items:
        names ++
          braces ++
          bracket(bracket_x, thickness, bottom) ++ [opening_barline(line_x, {0, bottom})],
      line_x: line_x
    }
  end

  defp braces_width([]), do: 0
  defp braces_width(_braced), do: brace_width() + @brace_gap

  # A thick line from the top staff's top line to the bottom staff's bottom
  # line, its hooks curling right over the staves.
  defp bracket(x, thickness, bottom) do
    line_x = x + thickness / 2

    [
      %Line{role: :bracket, x1: line_x, y1: 0, x2: line_x, y2: bottom, thickness: thickness},
      %Glyph{role: :bracket, glyph: :bracketTop, x: x, y: 0},
      %Glyph{role: :bracket, glyph: :bracketBottom, x: x, y: bottom}
    ]
  end

  defp name(nil = _part, _first?), do: ""
  defp name(%Part{name: name}, true = _first?), do: name
  defp name(%Part{short_name: nil, name: name}, false), do: name
  defp name(%Part{short_name: short_name}, false), do: short_name

  defp one_part({_top, bottom} = span) do
    case braced?(span) do
      true ->
        line_x = brace_width() + @brace_gap

        %__MODULE__{
          items: [%Brace{x: 0, y1: 0, y2: bottom}, opening_barline(line_x, span)],
          line_x: line_x
        }

      false ->
        %__MODULE__{items: [], line_x: 0}
    end
  end

  defp opening_barline(x, span) do
    SystemFrame.barline(x, Smufl.default("thinBarlineThickness"), span)
  end
end
