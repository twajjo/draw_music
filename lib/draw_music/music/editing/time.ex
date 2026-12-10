defmodule DrawMusic.Music.Editing.Time do
  @moduledoc """
  Edits that move music in time, for `DrawMusic.Music.Editing` (whose
  moduledoc has the score's rules): removing and deleting, shifting,
  inserting time, playing backwards, re-barring, and selecting a range.
  Those that move music (`shift/4`, `insert_time/5`, `delete/3`,
  `rebar_to/3`) also merge the tied pieces of a lone note back into one
  where they follow each other (`DrawMusic.Music.Ties.merge/1`).
  """

  alias DrawMusic.Music.{
    Context,
    Editing,
    Entry,
    Fillers,
    Score,
    Spans,
    Staves,
    Ties,
    Timeline,
    Wall
  }

  alias DrawMusic.Music.Editing.Rebuild

  @doc """
  `entries` with the time from `from` to `to` cleared on each of `staves`
  (`DrawMusic.Music.Staves`),
  in every voice: an item sounding into it from earlier is shortened to
  end at `from`, and every other item touching it goes. Nothing moves; the
  rebuild refills with rests whatever is left uncovered.
  """
  @spec clear_span([Entry.t()], [Staves.t()], non_neg_integer(), non_neg_integer()) ::
          [Entry.t()]
  def clear_span(entries, staves, from, to) do
    Enum.flat_map(entries, fn entry ->
      touched? =
        Staves.of_event(entry.event) in staves and entry.start < to and
          from < Entry.end_tick(entry)

      if touched?, do: trim_before(entry, from), else: [entry]
    end)
  end

  @doc "Clears the time from `from` to `to` on `staves` (see `clear_span/4`), for overwriting."
  @spec clear_time(Score.t(), Context.t(), non_neg_integer(), non_neg_integer(), [Staves.t()]) ::
          Editing.result()
  def clear_time(%Score{} = score, %Context{} = ctx, from, to, staves) do
    Rebuild.rebuild(score, ctx, clear_span(Timeline.flatten(score, ctx), staves, from, to))
  end

  @doc """
  Deletes events and closes the gap on each staff they were on: every
  later event on that staff moves left by the time emptied before it. Time
  another voice on the staff still sounds (with a note or a placed rest) is
  not a gap. Deleting a filler rest closes its gap.

  With a `wall`, only music before it moves left: what is at or after it
  stays, and the time freed before it is filled with rests.
  """
  @spec delete(Score.t(), Context.t(), [Editing.id()], Wall.t() | nil) :: Editing.result()
  def delete(%Score{} = score, %Context{} = ctx, ids, wall \\ nil) do
    {gone, kept} = Entry.select(Timeline.flatten(score, ctx), ids)

    gaps =
      gone
      |> Enum.group_by(&Staves.of_event(&1.event))
      |> Map.new(fn {staff, removed} ->
        covers =
          Enum.filter(kept, &(Staves.of_event(&1.event) == staff and not Fillers.filler?(&1)))

        {staff, Spans.emptied(removed, covers)}
      end)

    shifted =
      Enum.map(kept, fn
        entry when not is_nil(wall) and entry.start >= wall.at_tick ->
          entry

        entry ->
          closed =
            for {from, to} <- Map.get(gaps, Staves.of_event(entry.event), []),
                to <= entry.start do
              to - from
            end

          %{entry | start: entry.start - Enum.sum(closed)}
      end)

    Rebuild.rebuild(score, ctx, Ties.merge(shifted))
  end

  @doc """
  Where an insert at tick `at` on `staff` (`DrawMusic.Music.Staves`) lands, like a text cursor among
  characters: every note and rest is one, the rests that end the piece
  included, so it lands where it's put, never inside an item. Where a note
  or rest starts, there (in front of it); inside a note, where it ends;
  inside a rest, in front of it, so it stays in the bar it was put in.
  """
  @spec insert_point(Score.t(), Context.t(), Staves.t(), non_neg_integer()) ::
          non_neg_integer()
  def insert_point(%Score{} = score, %Context{} = ctx, {part_id, kind}, at) do
    spans =
      for %{event: %{part_id: ^part_id, staff: ^kind}} = entry <- Timeline.flatten(score, ctx),
          do: {entry.kind, entry.start, Entry.end_tick(entry)}

    Spans.cursor(spans, at)
  end

  @doc """
  Inserts `ticks` of time at absolute tick `at` on one staff
  (`DrawMusic.Music.Staves`): every event on `staff` starting at or after `at` moves right by `ticks`, through the end
  of the piece. An event sounding across `at` is split there and its tail
  moves; the tie between a note's halves is dropped, since they no longer
  touch. Filler rests don't move: the gaps between moved events move with
  them, and trailing filler shrinks, so bars are appended only when notes
  or placed rests run past the last one. The other staff is untouched.

  With a `wall`, only music before it moves: what is at or after it stays,
  and what would be pushed past it is refused (`:locked_full`) or dropped,
  as the wall says.
  """
  @spec insert_time(
          Score.t(),
          Context.t(),
          non_neg_integer(),
          pos_integer(),
          Staves.t(),
          Wall.t() | nil
        ) :: Editing.result()
  def insert_time(%Score{} = score, %Context{} = ctx, at, ticks, staff, wall \\ nil)
      when is_integer(at) and at >= 0 and is_integer(ticks) and ticks > 0 do
    {moved, still} =
      score
      |> Timeline.flatten(ctx)
      |> Enum.reject(&Fillers.filler?/1)
      |> Enum.reduce({[], []}, fn entry, {moved, still} ->
        case shifted_by_insert(entry, staff, at, ticks, wall) do
          {:moves, pieces} -> {pieces ++ moved, still}
          {:split, head, tail} -> {[tail | moved], [head | still]}
          :stays -> {moved, [entry | still]}
        end
      end)

    with {:ok, moved} <- hold(moved, wall) do
      Rebuild.rebuild(score, ctx, Ties.merge(still ++ moved))
    end
  end

  @doc """
  Re-reads a score written against `from_ctx` into the bars of `to_ctx`
  (after a time signature or pickup change): every event keeps its time
  from the start, events crossing the new bar lines are split into ties,
  and the score keeps at least as many bars as the music spanned.
  """
  @spec rebar_to(Score.t(), Context.t(), Context.t()) :: Editing.result()
  def rebar_to(%Score{} = score, %Context{} = from_ctx, %Context{} = to_ctx) do
    bars = bars_spanning(to_ctx, Timeline.end_tick(score, from_ctx))
    fresh = %{Score.new(bars) | parts: score.parts, tempos: score.tempos}
    Rebuild.rebuild(fresh, to_ctx, Ties.merge(Timeline.flatten(score, from_ctx)), score)
  end

  @doc "Removes the notes and rests with the given ids."
  @spec remove(Score.t(), Context.t(), [Editing.id()]) :: Editing.result()
  def remove(%Score{} = score, %Context{} = ctx, ids) do
    {_removed, kept} = Entry.select(Timeline.flatten(score, ctx), ids)
    Rebuild.rebuild(score, ctx, kept)
  end

  @doc """
  Plays the events backwards within the time they span. Ties inside the
  selection are flipped so they still point forward; ties into or out of
  it are dropped.
  """
  @spec reverse(Score.t(), Context.t(), [Editing.id()]) :: Editing.result()
  def reverse(%Score{} = score, %Context{} = ctx, ids) do
    ids = MapSet.new(ids)
    entries = Timeline.flatten(score, ctx)

    case Entry.select(entries, ids) do
      {[], _others} ->
        {:ok, score}

      {selected, _others} ->
        sum = Spans.mirror_sum(selected)
        flipped = Ties.flipped(selected, ids)
        Rebuild.rebuild(score, ctx, Enum.map(entries, &mirror(&1, ids, sum, flipped)))
    end
  end

  @doc """
  Ids of the events starting in ticks `from..to-1` on the given staves
  (all of the score's when none are given, see `DrawMusic.Music.Staves`). A
  filler rest counts only when it also ends within the range, so a band
  over a few notes doesn't take in a bar-long rest on the other staff.
  """
  @spec select_range(Score.t(), Context.t(), integer(), integer(), [Staves.t()] | nil) ::
          [Editing.id()]
  def select_range(%Score{} = score, %Context{} = ctx, from, to, nil = _staves) do
    select_range(score, ctx, from, to, Staves.of(score))
  end

  def select_range(%Score{} = score, %Context{} = ctx, from, to, staves) do
    for entry <- Timeline.flatten(score, ctx),
        entry.start >= from and entry.start < to,
        Staves.of_event(entry.event) in staves,
        not Fillers.filler?(entry) or Entry.end_tick(entry) <= to do
      entry.event.id
    end
  end

  @doc """
  Moves the given events `beats` time-signature units later (positive) or
  earlier. Events crossing a bar line are split into tied notes; measures
  are appended when needed.
  """
  @spec shift(Score.t(), Context.t(), [Editing.id()], integer()) :: Editing.result()
  def shift(%Score{} = score, %Context{} = ctx, ids, beats) when is_integer(beats) do
    delta = beats * Context.beat_ticks(ctx)

    with {:ok, entries} <-
           Rebuild.map_entries(score, ctx, ids, fn entry ->
             {:ok, %{entry | start: entry.start + delta, event: Fillers.claim(entry.event)}}
           end) do
      Rebuild.rebuild(score, ctx, Ties.merge(entries))
    end
  end

  defp bars_after(first, last, _bar) when last <= first, do: 1
  defp bars_after(first, last, bar), do: 1 + div(last - first + bar - 1, bar)

  # How many bars of `ctx` it takes to reach tick `last` (at least one).
  defp bars_spanning(ctx, last) do
    bars_after(Context.capacity(ctx, 0), last, Context.measure_ticks(ctx))
  end

  defp mirror(entry, ids, sum, flipped) do
    if entry.event.id in ids do
      %{
        entry
        | start: sum - Entry.end_tick(entry),
          event: Ties.put(entry.event, flipped[entry.event.id])
      }
    else
      entry
    end
  end

  # Moved music meeting a wall: nothing reaches past it, or the edit is
  # refused; with `:drop`, what is past it goes and what straddles it is
  # cut there (untied).
  defp hold(moved, nil), do: {:ok, moved}

  defp hold(moved, %Wall{at_tick: wall_tick, overflow: :refuse}) do
    if Enum.any?(moved, &(Entry.end_tick(&1) > wall_tick)),
      do: {:error, :locked_full},
      else: {:ok, moved}
  end

  defp hold(moved, %Wall{at_tick: wall_tick, overflow: :drop}) do
    {:ok,
     for entry <- moved, entry.start < wall_tick do
       if Entry.end_tick(entry) > wall_tick,
         do: %{entry | ticks: wall_tick - entry.start, event: Ties.put(entry.event, nil)},
         else: entry
     end}
  end

  # What inserting time does to an entry: on another staff, before `at`, or
  # at or past the wall, it stays; one sounding across `at` is split, its
  # tail moving; one starting at or after `at` moves.
  defp shifted_by_insert(
         %{event: %{part_id: part, staff: kind}} = entry,
         {part, kind},
         at,
         ticks,
         wall
       ) do
    cond do
      wall && entry.start >= wall.at_tick ->
        :stays

      entry.start >= at ->
        {:moves, [%{entry | start: entry.start + ticks}]}

      Entry.end_tick(entry) > at ->
        [head, tail] = split_at(entry, at, ticks)
        {:split, head, tail}

      true ->
        :stays
    end
  end

  defp shifted_by_insert(_entry, _staff, _at, _ticks, _wall), do: :stays

  # Head up to `at` (keeping the id), tail moved `gap` later with a fresh id
  # and whatever tie the event had.
  defp split_at(entry, at, gap) do
    head = %{entry | ticks: at - entry.start, event: Ties.put(entry.event, nil)}

    tail = %{
      entry
      | start: at + gap,
        ticks: Entry.end_tick(entry) - at,
        event: %{entry.event | id: Ecto.UUID.generate()}
    }

    [head, tail]
  end

  # An item sounding into cleared time from before `from` keeps its part
  # before it (untied); one starting inside it goes.
  defp trim_before(entry, from) when entry.start < from do
    [%{entry | ticks: from - entry.start, event: Ties.put(entry.event, nil)}]
  end

  defp trim_before(_entry, _from), do: []
end
