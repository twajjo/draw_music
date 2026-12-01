defmodule DrawMusic.Engraving.Header do
  @moduledoc """
  The start of a system: brace, each staff's clef, key signature and (on
  the first system) time signature, on the staves where the
  `DrawMusic.Engraving.StaffStack` puts them. `line_x` is where the staff lines begin; `width`
  where the first measure does.
  """

  alias DrawMusic.Engraving.{Brace, Glyph, Item, Smufl, Staff, StaffStack, SystemFrame}
  alias DrawMusic.Music.Context

  # Horizontal gaps, in staff spaces.
  @brace_gap 0.3
  @clef_pad 0.8
  @key_sign_gap 0.1
  @key_signature_pad 0.7
  @header_pad 1.0

  # Time signature digits sit on the second and fourth staff lines.
  @numerator_line 1
  @denominator_line 3
  @digit_glyphs List.to_tuple(
                  ~w(timeSig0 timeSig1 timeSig2 timeSig3 timeSig4 timeSig5 timeSig6 timeSig7 timeSig8 timeSig9)a
                )

  @enforce_keys [:items, :line_x, :width]
  defstruct [:items, :line_x, :width]

  @type t :: %__MODULE__{items: [Item.t()], line_x: float(), width: float()}

  @doc """
  The header of a system in `ctx`'s key and meter, for the staves of
  `staff_stack`: the brace, a bar line through all the staves where their
  lines begin, each staff's clef, the key signature, and on the first
  system (`first?`) the time signature.
  """
  @spec new(Context.t(), boolean(), StaffStack.t()) :: t()
  def new(ctx, first?, staff_stack) do
    line_x = SystemFrame.brace_width() + @brace_gap
    clef_x = line_x + @clef_pad
    bottom = StaffStack.bottom(staff_stack)

    clefs =
      for %{staff: {_part_id, kind}} = place <- staff_stack do
        glyph(:clef, clef_glyph(kind), clef_x, Staff.y(place, Staff.clef_step(place)))
      end

    key_x = clef_x + Enum.max(Enum.map(clefs, &Smufl.width(&1.glyph))) + @clef_pad
    {key, key_end} = key_signature(ctx.sf, key_x, staff_stack)
    {time, time_end} = header_time(ctx, key_end, first?, staff_stack)

    %__MODULE__{
      items:
        [
          %Brace{x: 0, y1: 0, y2: bottom},
          SystemFrame.barline(line_x, Smufl.default("thinBarlineThickness"), {0, bottom})
        ] ++ clefs ++ key ++ time,
      line_x: line_x,
      width: time_end + @header_pad
    }
  end

  # The clef each kind of staff opens with.
  defp clef_glyph(:treble), do: :gClef
  defp clef_glyph(:bass), do: :fClef
  defp clef_glyph(:treble_8vb), do: :gClef8vb
  defp clef_glyph(kind) when kind in [:alto, :tenor], do: :cClef

  defp digit_items(glyphs, x, y) do
    glyphs
    |> Enum.map_reduce(x, fn glyph, x -> {glyph(:time, glyph, x, y), x + Smufl.width(glyph)} end)
    |> elem(0)
  end

  defp digits(n) do
    n
    |> Integer.digits()
    |> Enum.map(&elem(@digit_glyphs, &1))
  end

  defp digits_width(glyphs), do: Enum.sum_by(glyphs, &Smufl.width/1)

  defp glyph(role, glyph, x, y), do: %Glyph{role: role, glyph: glyph, x: x, y: y}

  # Only the first system shows the time signature.
  defp header_time(ctx, x, true = _first?, staff_stack), do: time_signature(ctx, x, staff_stack)
  defp header_time(_ctx, x, false, _staff_stack), do: {[], x}

  defp key_glyph(sf) when sf > 0, do: :accidentalSharp
  defp key_glyph(_sf), do: :accidentalFlat

  defp key_signature(0, x, _staff_stack), do: {[], x}

  defp key_signature(sf, x, staff_stack) do
    glyph = key_glyph(sf)
    step = Smufl.width(glyph) + @key_sign_gap

    items =
      for place <- staff_stack,
          {position, i} <- Enum.with_index(Staff.key_signature_steps(place, sf)) do
        glyph(:key, glyph, x + i * step, Staff.y(place, position))
      end

    {items, x + abs(sf) * step + @key_signature_pad}
  end

  defp time_signature(%Context{time_symbol: :common}, x, staff_stack) do
    time_symbol(:timeSigCommon, x, staff_stack)
  end

  defp time_signature(%Context{time_symbol: :cut}, x, staff_stack) do
    time_symbol(:timeSigCutCommon, x, staff_stack)
  end

  defp time_signature(ctx, x, staff_stack) do
    numerator = digits(ctx.time_num)
    denominator = digits(ctx.time_den)
    width = max(digits_width(numerator), digits_width(denominator))

    items =
      for place <- staff_stack,
          {glyphs, line} <- [{numerator, @numerator_line}, {denominator, @denominator_line}],
          item <-
            digit_items(glyphs, x + (width - digits_width(glyphs)) / 2, Staff.top(place) + line) do
        item
      end

    {items, x + width}
  end

  defp time_symbol(glyph, x, staff_stack) do
    items = for place <- staff_stack, do: glyph(:time, glyph, x, Staff.middle(place))
    {items, x + Smufl.width(glyph)}
  end
end
