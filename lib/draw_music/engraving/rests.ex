defmodule DrawMusic.Engraving.Rests do
  @moduledoc """
  Lays out one measure's rests as drawing items (`DrawMusic.Engraving.Item`):
  the rests stored in the measure, a whole-bar rest on each empty staff,
  and the rests that fill the gaps between notes (`DrawMusic.Music.Gaps`).

  A rest that fills the bar alone on its staff is drawn as a whole rest
  centred in the bar, whatever the meter, and so is a silent bar
  (`DrawMusic.Music.Fillers.silent_bar?/2`): filler rests that take
  several values to fill the bar (a whole and a quarter in 5/4) are drawn
  as that one rest, carrying the first one's id. With several voices on a staff,
  odd voices' rests move up and even voices' rests move down.
  """

  alias DrawMusic.Engraving.{Glyph, Item, MeasureGeometry, Smufl, Staff, StaffStack}
  alias DrawMusic.Music.{Context, Duration, Fillers, Gaps, Measure, Staves}

  @half_space 0.5
  @dot_gap 0.3
  @dot_step 0.5
  @voice_rest_shift 2
  # A whole rest hangs from the staff's second line.
  @whole_rest_line 1

  @rest_glyphs %{
    whole: :restWhole,
    half: :restHalf,
    quarter: :restQuarter,
    eighth: :rest8th,
    sixteenth: :rest16th,
    thirty_second: :rest32nd,
    sixty_fourth: :rest64th,
    hundred_twenty_eighth: :rest128th,
    two_hundred_fifty_sixth: :rest256th
  }

  @doc """
  Which of `staves` (the score's) `measure` shows as a single whole rest
  centred in the bar (whatever the meter): a staff with nothing on it, a
  silent bar, or one rest filling the bar in a single voice. The editor
  hit-tests those rests where they're drawn, not at beat 1.
  """
  @spec bar_rest_staves(Measure.t(), pos_integer(), [Staves.t()]) :: [Staves.t()]
  def bar_rest_staves(%Measure{} = measure, capacity, staves) do
    voice_counts = Measure.voice_counts(measure)

    for staff <- staves,
        not Map.has_key?(voice_counts, staff) or Fillers.silent_bar?(measure, staff) or
          Enum.any?(
            measure.rests,
            &(Staves.of_event(&1) == staff and bar_rest?(&1, capacity, voice_counts[staff]))
          ),
        do: staff
  end

  @doc "The width of the whole rest drawn for a bar rest (staff spaces)."
  @spec bar_rest_width() :: float()
  def bar_rest_width, do: Smufl.width(:restWhole)

  @doc """
  Items for the rests of `measure` laid out in `geom` (whose `stack` has
  the score's staves): stored rests (one whole-bar rest for a silent bar), then a
  whole-bar rest on each empty staff, then rests in the gaps of each voice
  on a staff with notes.
  """
  @spec items(Measure.t(), MeasureGeometry.t(), Context.t()) :: [Item.t()]
  def items(%Measure{} = measure, %MeasureGeometry{} = geom, %Context{} = ctx) do
    voice_counts = Measure.voice_counts(measure)

    stored =
      measure.rests
      |> Enum.group_by(&Staves.of_event/1)
      |> Enum.flat_map(fn {staff, rests} ->
        staff_rests(measure, staff, rests, geom, voice_counts[staff])
      end)

    empty_staves =
      for place <- geom.stack, not Map.has_key?(voice_counts, place.staff) do
        bar_rest(place, geom, nil)
      end

    gaps =
      for rest <- Gaps.rests(measure, geom.capacity, ctx, StaffStack.staves(geom.stack)),
          Map.has_key?(voice_counts, Staves.of_event(rest)),
          item <- rest(rest, geom, voice_counts[Staves.of_event(rest)]),
          do: item

    stored ++ empty_staves ++ gaps
  end

  # Centred in the bar, on the staff at `place`; the editor's hit-testing
  # mirrors this (`barRestX` in assets/js/score_editor/geometry.js).
  defp bar_rest(place, geom, id) do
    x = geom.x + (geom.width - bar_rest_width()) / 2
    glyph(:restWhole, x, rest_y(:whole, place), id)
  end

  defp bar_rest?(rest, capacity, voices) do
    match?({0, ^capacity, 1}, {rest.offset, Duration.ticks(rest.value, rest.dots), voices})
  end

  defp glyph(glyph, x, y, id) do
    %Glyph{role: :rest, glyph: glyph, x: x, y: y, id: id}
  end

  defp placed_rest(rest, geom, shift) do
    place = StaffStack.place(geom.stack, Staves.of_event(rest))
    glyph = Map.fetch!(@rest_glyphs, rest.value)
    x = MeasureGeometry.x_at(geom, rest.offset)
    right = x + Smufl.width(glyph)
    dot_y = Staff.middle(place) - @half_space + shift

    dots =
      for i <- 0..(rest.dots - 1)//1 do
        %Glyph{role: :dot, glyph: :augmentationDot, x: right + @dot_gap + i * @dot_step, y: dot_y}
      end

    [glyph(glyph, x, rest_y(rest.value, place) + shift, rest.id) | dots]
  end

  defp rest(rest, %MeasureGeometry{capacity: capacity} = geom, voices) do
    if bar_rest?(rest, capacity, voices),
      do: [bar_rest(StaffStack.place(geom.stack, Staves.of_event(rest)), geom, rest.id)],
      else: placed_rest(rest, geom, voice_shift(rest.voice, voices))
  end

  defp rest_y(:whole, place), do: Staff.top(place) + @whole_rest_line
  defp rest_y(_value, place), do: Staff.middle(place)

  # A silent bar's rests are drawn as one whole-bar rest with the first
  # one's id; other stored rests one by one.
  defp staff_rests(measure, staff, rests, geom, voices) do
    case Fillers.silent_bar?(measure, staff) do
      true ->
        first = Enum.min_by(rests, & &1.offset)
        [bar_rest(StaffStack.place(geom.stack, staff), geom, first.id)]

      false ->
        Enum.flat_map(rests, &rest(&1, geom, voices))
    end
  end

  defp voice_shift(_voice, 1 = _voices), do: 0
  defp voice_shift(voice, _voices) when rem(voice, 2) == 1, do: -@voice_rest_shift
  defp voice_shift(_voice, _voices), do: @voice_rest_shift
end
