defmodule DrawMusic.Engraving.Header do
  @moduledoc """
  The start of a system: brace, clefs, key signature and (on the first
  system) time signature. `line_x` is where the staff lines begin; `width`
  where the first measure does.
  """

  alias DrawMusic.Engraving.{Brace, Glyph, Item, Smufl, Staff, SystemFrame}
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
  The header of a system in `ctx`'s key and meter: the brace, a bar line
  where the staff lines begin, both clefs, the key signature, and on the
  first system (`first?`) the time signature.
  """
  @spec new(Context.t(), boolean()) :: t()
  def new(ctx, first?) do
    line_x = SystemFrame.brace_width() + @brace_gap
    clef_x = line_x + @clef_pad

    clefs = [
      glyph(:clef, :gClef, clef_x, Staff.y(:treble, Staff.clef_step(:treble))),
      glyph(:clef, :fClef, clef_x, Staff.y(:bass, Staff.clef_step(:bass)))
    ]

    key_x = clef_x + max(Smufl.width(:gClef), Smufl.width(:fClef)) + @clef_pad
    {key, key_end} = key_signature(ctx.sf, key_x)
    {time, time_end} = header_time(ctx, key_end, first?)

    %__MODULE__{
      items:
        [
          %Brace{x: 0, y1: 0, y2: Staff.bottom()},
          SystemFrame.barline(line_x, Smufl.default("thinBarlineThickness"))
        ] ++ clefs ++ key ++ time,
      line_x: line_x,
      width: time_end + @header_pad
    }
  end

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
  defp header_time(ctx, x, true = _first?), do: time_signature(ctx, x)
  defp header_time(_ctx, x, false), do: {[], x}

  defp key_glyph(sf) when sf > 0, do: :accidentalSharp
  defp key_glyph(_sf), do: :accidentalFlat

  defp key_signature(0, x), do: {[], x}

  defp key_signature(sf, x) do
    glyph = key_glyph(sf)
    step = Smufl.width(glyph) + @key_sign_gap

    items =
      for staff <- [:treble, :bass],
          {position, i} <- Enum.with_index(Staff.key_signature_steps(staff, sf)) do
        glyph(:key, glyph, x + i * step, Staff.y(staff, position))
      end

    {items, x + abs(sf) * step + @key_signature_pad}
  end

  defp time_signature(%Context{time_symbol: :common}, x), do: time_symbol(:timeSigCommon, x)
  defp time_signature(%Context{time_symbol: :cut}, x), do: time_symbol(:timeSigCutCommon, x)

  defp time_signature(ctx, x) do
    numerator = digits(ctx.time_num)
    denominator = digits(ctx.time_den)
    width = max(digits_width(numerator), digits_width(denominator))

    items =
      for staff <- [:treble, :bass],
          {glyphs, line} <- [{numerator, @numerator_line}, {denominator, @denominator_line}],
          item <-
            digit_items(glyphs, x + (width - digits_width(glyphs)) / 2, Staff.top(staff) + line) do
        item
      end

    {items, x + width}
  end

  defp time_symbol(glyph, x) do
    items = for staff <- [:treble, :bass], do: glyph(:time, glyph, x, Staff.middle(staff))
    {items, x + Smufl.width(glyph)}
  end
end
