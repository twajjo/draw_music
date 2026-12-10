defmodule DrawMusic.Music.Editing.Parts do
  @moduledoc """
  A new list of parts applied to a score (the parts dialog's Apply), part
  by part id:

    * a part missing from the list takes its notes and rests with it;
    * a new id is an empty part (filled with bar rests);
    * the parts follow the list's order; names change no note;
    * a part whose layout changes keeps its notes: a grand part put on one
      staff moves the other staff's notes onto it, into a free voice; a
      one-staff part made grand keeps its notes on the treble (or the
      bass, if that was its staff); one staff for another relabels them.

  Then every note must be within its part's instrument's range
  (`DrawMusic.Music.Ranges`), or the whole change is refused; notes that
  were already outside it (saved before parts had ranges) are left alone.
  """

  alias DrawMusic.Music.Editing.Rebuild

  alias DrawMusic.Music.{
    Context,
    Entry,
    Fillers,
    Note,
    Part,
    Ranges,
    Score,
    StaffCrossing,
    Staves,
    Timeline
  }

  @max_parts 16

  @typedoc "First and last bar (counted from 1) of the notes that kept a change from applying."
  @type bars :: {pos_integer(), pos_integer()}

  @typedoc "Why a parts change was refused."
  @type error ::
          {:out_of_range, pos_integer(), bars()}
          | {:no_free_voice, bars()}
          | :no_parts
          | :too_many_parts

  @doc "`score` with `parts` (see the module doc), or why not."
  @spec apply(Score.t(), Context.t(), [Part.t()]) :: {:ok, Score.t()} | {:error, error()}
  def apply(_score, _ctx, []), do: {:error, :no_parts}
  def apply(_score, _ctx, parts) when length(parts) > @max_parts, do: {:error, :too_many_parts}

  def apply(%Score{} = score, %Context{} = ctx, parts) do
    applied = %{score | parts: parts}
    entries = kept_entries(score, ctx, parts)

    with {:ok, entries} <- relayout(entries, score, applied),
         {:ok, rebuilt} <- Rebuild.rebuild(applied, ctx, entries, score),
         :ok <- check_range(score, rebuilt) do
      {:ok, rebuilt}
    end
  end

  @doc "The most parts a score can have."
  @spec max_parts() :: pos_integer()
  def max_parts, do: @max_parts

  # The bars (counted from 1) of the measure indexes given.
  defp bar_span(indexes), do: {Enum.min(indexes) + 1, Enum.max(indexes) + 1}

  # Every note must fit its part, except those already outside it before
  # the change (saved before parts had ranges), which are left alone.
  defp check_range(before, score) do
    already = MapSet.new(Ranges.outside(before), fn {_index, note} -> note.id end)

    case Enum.reject(Ranges.outside(score), fn {_index, note} -> note.id in already end) do
      [] ->
        :ok

      outside ->
        {:error, {:out_of_range, length(outside), bar_span(Enum.map(outside, &elem(&1, 0)))}}
    end
  end

  # The staff a one-staff part's notes go on when it is made grand.
  defp grand_staff(:bass), do: :bass
  defp grand_staff(_kind), do: :treble

  # The entries of the parts still in the list (filler is written afresh).
  defp kept_entries(score, ctx, parts) do
    ids = MapSet.new(parts, & &1.id)

    score
    |> Timeline.flatten(ctx)
    |> Enum.reject(&(Fillers.filler?(&1) or &1.event.part_id not in ids))
  end

  # Each measure index, by the id of an event in it.
  defp measure_of(score) do
    for {measure, index} <- Enum.with_index(score.measures),
        event <- measure.notes ++ measure.rests,
        into: %{},
        do: {event.id, index}
  end

  # Moves the notes of `part_id`'s staff that goes away onto `kind`, one at
  # a time; their rests go. A note in unison with a chord there joins it
  # (as one note); one with no free voice is collected, to refuse the change.
  defp merge_staves(entries, {part_id, gone, kind}, staves) do
    {leaving, staying} = Enum.split_with(entries, &(Staves.of_event(&1.event) == {part_id, gone}))
    ties = for %Entry{kind: :note, event: note} <- leaving, into: %{}, do: {note.id, note.tie_to}
    staying = relabel(staying, part_id, fn _staff -> kind end)

    {moved, stuck} =
      for %Entry{kind: :note} = entry <- leaving,
          reduce: {staying ++ Enum.filter(leaving, &(&1.kind == :note)), []} do
        {entries, stuck} -> move_onto(entries, stuck, entry.event.id, kind, staves)
      end

    {restore_ties(moved, ties), stuck}
  end

  defp move_onto(entries, stuck, id, kind, staves) do
    case StaffCrossing.restaff(entries, id, kind, staves) do
      {:ok, entries} -> {entries, stuck}
      {:error, :duplicate} -> {Entry.replace(entries, id, []), stuck}
      {:error, :overlap} -> {entries, [id | stuck]}
    end
  end

  # The part's notes and rests, with `staff_of` giving each one's new staff.
  defp relabel(entries, part_id, staff_of) do
    Enum.map(entries, fn
      %Entry{event: %{part_id: ^part_id} = event} = entry ->
        %{entry | event: %{event | staff: staff_of.(event.staff)}}

      entry ->
        entry
    end)
  end

  # Gives each part's notes and rests the staves of its new layout.
  defp relayout(entries, score, applied) do
    old = Map.new(score.parts, &{&1.id, &1.layout})
    staves = Staves.of(applied)

    {entries, stuck} =
      Enum.reduce(applied.parts, {entries, []}, fn part, {entries, stuck} ->
        {entries, more} = restaff_part(entries, part, Map.get(old, part.id), staves)
        {entries, more ++ stuck}
      end)

    case stuck do
      [] ->
        {:ok, entries}

      ids ->
        measures = measure_of(score)
        {:error, {:no_free_voice, bar_span(Enum.map(ids, &Map.fetch!(measures, &1)))}}
    end
  end

  # A new part, or one whose layout is unchanged, keeps its staves.
  defp restaff_part(entries, %Part{layout: layout}, layout, _staves), do: {entries, []}
  defp restaff_part(entries, %Part{}, nil, _staves), do: {entries, []}

  defp restaff_part(entries, %Part{id: id, layout: :grand}, single, _staves) do
    {relabel(entries, id, fn _staff -> grand_staff(single) end), []}
  end

  defp restaff_part(entries, %Part{id: id, layout: kind}, :grand, staves) do
    merge_staves(entries, {id, vanishing(kind), kind}, staves)
  end

  defp restaff_part(entries, %Part{id: id, layout: kind}, _single, _staves) do
    {relabel(entries, id, fn _staff -> kind end), []}
  end

  # The moved notes' ties put back (`Rebuild` drops any that no longer join
  # two notes of one staff).
  defp restore_ties(entries, ties) do
    Enum.map(entries, fn
      %Entry{kind: :note, event: %Note{id: id} = note} = entry when is_map_key(ties, id) ->
        %{entry | event: %{note | tie_to: ties[id]}}

      entry ->
        entry
    end)
  end

  # The staff a grand part loses when put on one staff of `kind`.
  defp vanishing(:bass), do: :treble
  defp vanishing(_kind), do: :bass
end
