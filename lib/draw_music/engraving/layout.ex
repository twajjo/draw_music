defmodule DrawMusic.Engraving.Layout do
  @moduledoc """
  Engraves a score: the position of everything drawn, in staff spaces with
  y pointing down.

  `layout/3` returns a `DrawMusic.Engraving.Engraved`: systems
  (`DrawMusic.Engraving.System`) stacked down the page, each with the
  geometry of its measures (`DrawMusic.Engraving.MeasureGeometry`) and the
  items drawn in it (`DrawMusic.Engraving.Item`), positioned relative to
  the system's treble top line.

  Options:

    * `width`: `:infinity` (the default) lays the whole piece out as one long
      system. A number wraps measures into systems of that width, each
      stretched to fill it, except a last system less than 60% full.
    * `spacing`: staff spaces per quarter note (default 8).
    * `marking`: the opening tempo marking's words, e.g. "Moderato". Given,
      the score opens with "Moderato ♩ = 100" (the context's tempo) over
      its first beat; nil (the default) leaves the opening tempo undrawn.
  """

  alias DrawMusic.Engraving.{
    Anchor,
    Column,
    Engraved,
    Header,
    Item,
    MeasureGeometry,
    Notes,
    Rests,
    StaffStack,
    System,
    SystemFrame,
    TempoMark,
    TempoRows,
    Tie
  }

  alias DrawMusic.Music.{Context, Duration, Measure, Score, Staves, TempoChange, Timeline}

  @spacing 8
  @min_stretch_fill 0.6

  # Horizontal gaps, in staff spaces.
  # Room before every note and rest: clicking there inserts ahead of it.
  @insert_gap 2.0
  # The least room after a column's notehead (for dots and flags).
  @min_note_space 2.5
  @right_pad 1.0
  @tie_gap 0.1
  # A tie continued from the previous system starts this far before the
  # first note's measure content.
  @tie_lead_in 1.0

  # Vertical room, in staff spaces.
  @margin 2.0
  @clearance 1.0
  @system_gap 4.0
  @tie_offset 0.6

  @type option ::
          {:width, :infinity | number()} | {:spacing, number()} | {:marking, String.t() | nil}

  # A score with no measures (e.g. imported from an empty file) is drawn
  # as one empty bar.
  @spec layout(Score.t(), Context.t(), [option()]) :: Engraved.t()
  def layout(score, ctx, opts \\ [])

  def layout(%Score{measures: []} = score, ctx, opts) do
    layout(%{score | measures: [Measure.new()]}, ctx, opts)
  end

  def layout(%Score{} = score, %Context{} = ctx, opts) do
    width = Keyword.get(opts, :width, :infinity)
    scale = Keyword.get(opts, :spacing, @spacing) / Duration.ppq()
    last = length(score.measures) - 1
    tied_in = tied_in(score)
    staff_stack = score |> Staves.of() |> StaffStack.new()

    # Each measure at its natural width; systems place and stretch them.
    measures =
      score.measures
      |> Enum.zip(Timeline.bars(score, ctx))
      |> Enum.with_index()
      |> Enum.map(fn {{measure, {start, capacity}}, index} ->
        {measure, natural_geometry(measure, index, {start, capacity}, scale, staff_stack)}
      end)

    {systems, anchors} =
      measures
      |> break(width, ctx, score.parts)
      |> Enum.with_index()
      |> Enum.map_reduce(%{}, fn {group, index}, anchors ->
        {system, system_anchors} = system(group, {index, last}, width, ctx, tied_in, score.parts)
        located = Map.new(system_anchors, fn {id, anchor} -> {id, %{anchor | system: index}} end)
        {system, Map.merge(anchors, located)}
      end)

    {systems, height} =
      systems
      |> add_ties(score, anchors)
      |> add_tempos(score, opening_tempo(Keyword.get(opts, :marking), ctx))
      |> stack()

    %Engraved{
      width: Enum.max_by(systems, & &1.width).width,
      height: height,
      systems: systems
    }
  end

  @doc "Absolute tick at `x` in the measure laid out as `geom` (not snapped to a grid)."
  @spec tick_at(MeasureGeometry.t(), number()) :: float()
  def tick_at(%MeasureGeometry{} = geom, x) do
    geom.start_tick + MeasureGeometry.offset_at(geom, x)
  end

  @doc "x of absolute tick `tick` in the measure laid out as `geom`."
  @spec x_of(MeasureGeometry.t(), number()) :: float()
  def x_of(%MeasureGeometry{} = geom, tick) do
    MeasureGeometry.x_at(geom, tick - geom.start_tick)
  end

  defp add_measure([current | done], measure, used, width) when used <= width do
    [current ++ [measure] | done]
  end

  defp add_measure(systems, measure, _used, _width), do: [[measure] | systems]

  # Each tempo change goes above the system it falls in, clear of whatever
  # rises above the treble staff where it is (`TempoRows`). The opening
  # marking goes over the first beat, like a change there.
  defp add_tempos(systems, %Score{tempos: []}, nil), do: systems

  defp add_tempos(systems, %Score{tempos: tempos}, opening) do
    by_system =
      tempos
      |> Enum.sort_by(& &1.tick)
      |> Enum.flat_map(&tempo_pieces(&1, systems))
      |> Kernel.++(opening_piece(opening, systems))
      |> Enum.group_by(&elem(&1, 0), &elem(&1, 1))

    Enum.map(systems, fn system ->
      case Map.get(by_system, system.index) do
        nil -> system
        marks -> %{system | items: system.items ++ TempoRows.place(marks, system.items)}
      end
    end)
  end

  defp add_ties(systems, score, anchors) do
    by_system =
      for m <- score.measures,
          n <- m.notes,
          from = n.tie_to && anchors[n.id],
          to = from && anchors[n.tie_to],
          to,
          tie <- tie_items(from, to, systems) do
        tie
      end

    by_system = Enum.group_by(by_system, &elem(&1, 0), &elem(&1, 1))
    Enum.map(systems, fn s -> %{s | items: s.items ++ Map.get(by_system, s.index, [])} end)
  end

  defp away_from(:up), do: :down
  defp away_from(_stem_dir), do: :up

  defp break(measures, :infinity, _ctx, _parts), do: [measures]

  defp break(measures, width, ctx, parts) do
    measures
    |> Enum.reduce([], fn
      measure, [] ->
        [[measure]]

      {_m, geom} = measure, [current | _done] = systems ->
        header = Header.new(ctx, length(systems) == 1, geom.stack, parts)
        used = header.width + natural_width(current) + geom.width
        add_measure(systems, measure, used, width)
    end)
    |> Enum.reverse()
  end

  defp end_place(system) do
    geom = List.last(system.measures)
    {system, MeasureGeometry.x_at(geom, geom.capacity)}
  end

  defp fill(natural, available, true = _last?) when natural / available < @min_stretch_fill do
    1.0
  end

  defp fill(natural, available, _last?), do: available / natural

  # A measure at its natural width, x from its left edge: a column for each
  # moment something starts (and beat 1), each one gap after the room the
  # previous one needs.
  defp natural_geometry(measure, index, {start, capacity}, scale, staff_stack) do
    starts =
      [{0, nil} | Enum.map(measure.notes ++ measure.rests, &{&1.offset, &1.staff})]
      |> Enum.group_by(&elem(&1, 0), &elem(&1, 1))
      |> Enum.map(fn {offset, staves} ->
        {offset, staves |> Enum.reject(&is_nil/1) |> Enum.uniq()}
      end)
      |> Enum.sort()

    room = fn ticks ->
      max(@min_note_space, ticks * scale)
    end

    nexts = Enum.map(tl(starts), &elem(&1, 0)) ++ [capacity]

    {columns, content_end} =
      starts
      |> Enum.zip(nexts)
      |> Enum.map_reduce(@insert_gap, fn {{offset, staves}, next}, x ->
        column = %Column{offset: offset, x: x, staves: Enum.sort(staves)}
        {column, x + room.(next - offset) + @insert_gap}
      end)

    content_end = content_end - @insert_gap

    %MeasureGeometry{
      index: index,
      x: 0.0,
      width: content_end + @right_pad,
      start_tick: start,
      capacity: capacity,
      content_x: @insert_gap,
      content_end: content_end,
      scale: scale,
      gap: @insert_gap,
      columns: columns,
      bar_rests:
        for(
          {_part_id, kind} <-
            Rests.bar_rest_staves(measure, capacity, StaffStack.staves(staff_stack)),
          do: kind
        ),
      stack: staff_stack
    }
  end

  defp natural_width(group), do: Enum.sum_by(group, fn {_m, geom} -> geom.width end)

  defp opening_piece(nil, _systems), do: []

  defp opening_piece({words, bpm}, systems) do
    {system, x} = tick_place(systems, 0)
    mark = %TempoMark{id: nil, x: x, y: 0.0, bpm: bpm, words: words, width: 0.0}
    [{system.index, %{mark | width: TempoMark.width(mark)}}]
  end

  # The opening marking's words and tempo, or nil when none is drawn.
  defp opening_tempo(nil, _ctx), do: nil
  defp opening_tempo(words, %Context{tempo_bpm: bpm}), do: {words, bpm}

  defp place_in(system, tick) do
    case Enum.find(
           system.measures,
           &(tick >= &1.start_tick and tick < &1.start_tick + &1.capacity)
         ) do
      nil -> nil
      geom -> {system, x_of(geom, tick)}
    end
  end

  # Each system gets room above and below for whatever sticks out of its
  # staves.
  # Each system's band runs from where the one above ended to past its gap;
  # the last one's ends with its own ink, at the page's height.
  defp stack(systems) do
    {systems, bottom} =
      Enum.map_reduce(systems, 0.0, fn system, y ->
        {top, bottom} =
          system.items
          |> Enum.flat_map(&Item.y_range/1)
          |> Enum.min_max()

        staves_bottom = StaffStack.bottom(hd(system.measures).stack)
        above = max(@margin, -top + @clearance)
        below = max(@margin, bottom - staves_bottom + @clearance)
        system_y = y + above
        next = system_y + staves_bottom + below + @system_gap
        {%{system | y: system_y, top: y, bottom: next}, next}
      end)

    height = bottom - @system_gap
    {List.update_at(systems, -1, &%{&1 | bottom: height}), height}
  end

  defp stretch(:infinity, _header, _natural, _last?), do: 1.0
  defp stretch(width, header, natural, last?), do: fill(natural, width - header, last?)

  # System `index` of the score's systems (the last measure's index `last`).
  defp system([{_m, first_geom} | _] = group, {index, last}, width, ctx, tied_in, parts) do
    staff_stack = first_geom.stack
    header = Header.new(ctx, index == 0, staff_stack, parts)
    natural = natural_width(group)
    {_m, last_geom} = List.last(group)
    factor = stretch(width, header.width, natural, last_geom.index == last)

    {placed, system_width} =
      Enum.map_reduce(group, header.width, fn {measure, natural_geom}, x ->
        place = &(x + &1 * factor)

        geom = %{
          natural_geom
          | x: x,
            width: natural_geom.width * factor,
            content_x: place.(natural_geom.content_x),
            content_end: place.(natural_geom.content_end),
            scale: natural_geom.scale * factor,
            gap: natural_geom.gap * factor,
            columns: Enum.map(natural_geom.columns, &%{&1 | x: place.(&1.x)})
        }

        {{measure, geom}, x + geom.width}
      end)

    {note_items, anchors} =
      Enum.reduce(placed, {[], %{}}, fn {measure, geom}, {items, anchors} ->
        tied = Map.get(tied_in, geom.index, MapSet.new())
        {more, more_anchors} = Notes.items(measure, geom.index, geom, ctx, tied)
        {items ++ more, Map.merge(anchors, more_anchors)}
      end)

    geoms = Enum.map(placed, &elem(&1, 1))

    items =
      header.items ++
        SystemFrame.staff_lines(header.line_x, system_width, staff_stack) ++
        SystemFrame.barlines(geoms, last, staff_stack) ++ note_items

    {%System{index: index, width: system_width, measures: geoms, items: items}, anchors}
  end

  defp tempo_mark(change, x, ramp) do
    mark = %TempoMark{
      id: change.id,
      x: x,
      y: 0.0,
      bpm: change.bpm,
      to_bpm: change.to_bpm,
      ramp: ramp,
      width: 0.0
    }

    %{mark | width: TempoMark.width(mark)}
  end

  # {system index, mark} for each system a change is drawn in.
  defp tempo_pieces(%TempoChange{to_tick: nil} = change, systems) do
    {system, x} = tick_place(systems, change.tick)
    [{system.index, tempo_mark(change, x, nil)}]
  end

  defp tempo_pieces(%TempoChange{} = change, systems) do
    {first, x} = tick_place(systems, change.tick)
    {last, to_x} = tick_place(systems, change.to_tick)
    ramp = if change.to_bpm < change.bpm, do: :rit, else: :accel

    for system <- Enum.slice(systems, first.index..last.index) do
      start? = system.index == first.index
      end? = system.index == last.index
      from = if start?, do: x, else: hd(system.measures).content_x - @tie_lead_in
      line_to = if end?, do: to_x, else: system.width

      mark = %{tempo_mark(change, from, ramp) | line_to: line_to, start?: start?, end?: end?}
      {system.index, mark}
    end
  end

  # The system and x of an absolute tick (past the end: the end).
  defp tick_place(systems, tick) do
    Enum.find_value(systems, &place_in(&1, tick)) || end_place(List.last(systems))
  end

  defp tie(x1, x2, note_y, :down), do: %Tie{x1: x1, x2: x2, y: note_y + @tie_offset, dir: :down}
  defp tie(x1, x2, note_y, :up), do: %Tie{x1: x1, x2: x2, y: note_y - @tie_offset, dir: :up}

  # Ties curve away from the stem. One crossing a system break is drawn as
  # two halves: to the end of the first system, and from the start of the
  # next system's first measure.
  defp tie_items(%Anchor{system: system} = from, %Anchor{system: system} = to, _systems) do
    dir = away_from(from.dir)
    [{system, tie(from.x1 + @tie_gap, to.x0 - @tie_gap, from.y, dir)}]
  end

  defp tie_items(%Anchor{} = from, %Anchor{} = to, systems) do
    dir = away_from(from.dir)
    source = Enum.at(systems, from.system)
    target = Enum.at(systems, to.system)
    continued_x = hd(target.measures).content_x - @tie_lead_in

    [
      {from.system, tie(from.x1 + @tie_gap, source.width, from.y, dir)},
      {to.system, tie(continued_x, to.x0 - @tie_gap, to.y, dir)}
    ]
  end

  # Measure index => ids of notes continuing a tie from the measure before.
  defp tied_in(score) do
    indexed = Enum.with_index(score.measures)
    measure_of = for {m, i} <- indexed, n <- m.notes, into: %{}, do: {n.id, i}

    for {m, i} <- indexed, n <- m.notes, n.tie_to, measure_of[n.tie_to] == i + 1, reduce: %{} do
      acc -> Map.update(acc, i + 1, MapSet.new([n.tie_to]), &MapSet.put(&1, n.tie_to))
    end
  end
end
