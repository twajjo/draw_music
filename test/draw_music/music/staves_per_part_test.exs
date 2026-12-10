defmodule DrawMusic.Music.StavesPerPartTest do
  @moduledoc """
  Two parts' staves of one kind (a synth lead's treble staff above the
  piano's)
  are different staves: their notes never make one chord, a tie, a beam
  or a shared gap.
  """
  use ExUnit.Case, async: true

  import DrawMusic.MusicHelpers, only: [pitch!: 1, placement: 2]

  alias DrawMusic.Engraving.Layout
  alias DrawMusic.Music.{Beaming, Context, Duration, Editing, Entry, Fillers, Gaps, Measure}
  alias DrawMusic.Music.{Note, Part, Score, Session, Staves, Ties, Timeline}

  @ctx %Context{}
  @quarter Duration.ticks(:quarter)
  @eighth Duration.ticks(:eighth)

  setup do
    # A one-staff part with the piano's range, so its notes can go as low
    # as the piano's: what is tested is staff crossing, not range.
    lead = %{Part.grand(80) | layout: :treble}
    piano = Part.grand(0)
    %{lead: lead.id, piano: piano.id, parts: [lead, piano]}
  end

  test "notes starting together on two parts' treble staves are two chords", ctx do
    [a, b] = entries([note(ctx.lead, 0, :quarter), note(ctx.piano, 0, :quarter)], ctx)

    refute Entry.chord_key(a) == Entry.chord_key(b)
  end

  test "a note can't be tied to the same pitch on another part's staff", ctx do
    [a, b] = entries([note(ctx.lead, 0, :quarter), note(ctx.piano, @quarter, :quarter)], ctx)

    refute Ties.tieable?(a, b)
  end

  test "eighths on two parts' staves are beamed apart", ctx do
    notes =
      for part <- [ctx.lead, ctx.piano], offset <- [0, @eighth], do: note(part, offset, :eighth)

    groups = Beaming.groups(%{Measure.new() | notes: notes}, @ctx, 0)

    assert Enum.sort(Enum.map(groups, & &1.part_id)) == Enum.sort([ctx.lead, ctx.piano])
  end

  test "deleting a lead note closes the gap on the lead's staff only", ctx do
    lead_notes = [note(ctx.lead, 0, :quarter), note(ctx.lead, @quarter, :quarter)]
    piano_note = note(ctx.piano, @quarter, :quarter)
    score = score([piano_note | lead_notes], ctx)

    {:ok, edited} = Editing.delete(score, @ctx, [hd(lead_notes).id])

    starts =
      for e <- Timeline.flatten(edited, @ctx),
          e.kind == :note,
          into: %{},
          do: {e.event.id, e.start}

    assert starts[List.last(lead_notes).id] == 0
    assert starts[piano_note.id] == @quarter
  end

  test "inserting time on the lead's staff moves the lead's music only", ctx do
    lead_note = note(ctx.lead, 0, :quarter)
    piano_note = note(ctx.piano, 0, :quarter)
    score = score([lead_note, piano_note], ctx)

    {:ok, moved} = Editing.insert_time(score, @ctx, 0, @quarter, {ctx.lead, :treble})

    starts =
      for e <- Timeline.flatten(moved, @ctx),
          e.kind == :note,
          into: %{},
          do: {e.event.id, e.start}

    assert starts[lead_note.id] == @quarter
    assert starts[piano_note.id] == 0
  end

  test "a piano note can go under a longer lead note, in the same voice", ctx do
    score = score([note(ctx.lead, 0, :half)], ctx)
    at = %{part_id: ctx.piano, staff: :treble, offset: 0, value: :quarter, voice: 1}

    assert {:ok, _score, _id} = Editing.place_note(score, @ctx, 0, placement("C4", at))
  end

  test "stepping a lead note later leaves the piano's treble music in place", ctx do
    lead_note = note(ctx.lead, 0, :quarter)
    piano_notes = [note(ctx.piano, 0, :quarter), note(ctx.piano, @quarter, :quarter)]
    score = score([lead_note | piano_notes], ctx)

    score = Editing.fill_rests(score, @ctx)
    {:ok, moved, _ids} = Editing.step(score, @ctx, [lead_note.id], :later)

    starts =
      for e <- Timeline.flatten(moved, @ctx),
          e.kind == :note,
          into: %{},
          do: {e.event.id, e.start}

    assert starts[lead_note.id] == @quarter
    assert Enum.map(piano_notes, &starts[&1.id]) == [0, @quarter]
  end

  test "the insert point is found among the given part's staff only", ctx do
    score = score([note(ctx.piano, 0, :half)], ctx)

    assert Editing.insert_point(score, @ctx, {ctx.piano, :treble}, @quarter) == 2 * @quarter
    assert Editing.insert_point(score, @ctx, {ctx.lead, :treble}, @quarter) == @quarter
  end

  test "a range selects on every staff of the score, or on those given", ctx do
    lead_note = note(ctx.lead, 0, :quarter)
    piano_note = note(ctx.piano, 0, :quarter)
    score = score([lead_note, piano_note], ctx)
    ids = &MapSet.new/1

    all = Editing.select_range(score, @ctx, 0, @quarter)
    lead_only = Editing.select_range(score, @ctx, 0, @quarter, [{ctx.lead, :treble}])

    assert MapSet.subset?(ids.([lead_note.id, piano_note.id]), ids.(all))
    assert lead_note.id in lead_only
    refute piano_note.id in lead_only
  end

  test "an empty bar gets filler rests on every part's staves, each in its part", ctx do
    score = score([], ctx)

    rests = Gaps.rests(hd(score.measures), Context.measure_ticks(@ctx), @ctx, Staves.of(score))

    assert Enum.map(rests, &Staves.of_event/1) == Staves.of(score)
  end

  test "the lead can have a silent bar while the piano plays", ctx do
    session = Session.new(score([note(ctx.piano, 0, :quarter)], ctx), @ctx)
    [measure] = session.score.measures

    assert Fillers.silent_bar?(measure, {ctx.lead, :treble})
    refute Fillers.silent_bar?(measure, {ctx.piano, :treble})
  end

  test "notes together on two parts' treble staves are drawn as two chords", ctx do
    score = score([note(ctx.lead, 0, :quarter), note(ctx.piano, 0, :quarter)], ctx)

    stems =
      for system <- Layout.layout(score, @ctx).systems, %{role: :stem} <- system.items, do: 1

    assert length(stems) == 2
  end

  test "a lead note dragged low stays on the lead's staff, on ledger lines", ctx do
    lead_note = note(ctx.lead, 0, :quarter)
    {low, _alter} = pitch!("C3")

    {:ok, moved, id} =
      Editing.move_to_staff(score([lead_note], ctx), @ctx, lead_note.id, :treble, low)

    assert %Note{part_id: part_id, staff: :treble, step: ^low} = find(moved, id)
    assert part_id == ctx.lead
  end

  test "a piano note dragged as low crosses to the piano's bass staff", ctx do
    piano_note = note(ctx.piano, 0, :quarter)
    {low, _alter} = pitch!("C3")

    {:ok, moved, id} =
      Editing.move_to_staff(score([piano_note], ctx), @ctx, piano_note.id, :treble, low)

    assert %Note{part_id: part_id, staff: :bass} = find(moved, id)
    assert part_id == ctx.piano
  end

  test "transposing a lead note far down keeps it on the lead's staff", ctx do
    lead_note = note(ctx.lead, 0, :quarter)

    {:ok, moved} = Editing.move_steps(score([lead_note], ctx), @ctx, [lead_note.id], -14)

    assert %Note{staff: :treble} = find(moved, lead_note.id)
  end

  test "Put on the bass staff leaves a lead note alone and moves a piano note", ctx do
    lead_note = note(ctx.lead, 0, :quarter)
    piano_note = note(ctx.piano, 0, :quarter)
    score = score([lead_note, piano_note], ctx)

    {:ok, put} = Editing.put_on_staff(score, @ctx, [lead_note.id, piano_note.id], :bass)

    assert %Note{staff: :treble} = find(put, lead_note.id)
    assert %Note{staff: :bass} = find(put, piano_note.id)
  end

  test "a piano note crossing to the bass doesn't join a chord on another part's bass", ctx do
    organ = Part.grand(19)

    organ_note = %{
      note(organ.id, 0, :quarter)
      | staff: :bass,
        voice: 2,
        step: elem(pitch!("C3"), 0)
    }

    piano_note = note(ctx.piano, 0, :quarter)
    parts = %{ctx | parts: [organ | tl(ctx.parts)]}
    {low, _alter} = pitch!("B2")

    {:ok, moved, id} =
      Editing.move_to_staff(
        score([organ_note, piano_note], parts),
        @ctx,
        piano_note.id,
        :treble,
        low
      )

    assert %Note{staff: :bass, voice: 1} = find(moved, id)
  end

  defp entries(notes, ctx) do
    for e <- Timeline.flatten(score(notes, ctx), @ctx), e.kind == :note, do: e
  end

  defp find(score, id) do
    Enum.find_value(score.measures, fn measure -> Enum.find(measure.notes, &(&1.id == id)) end)
  end

  defp note(part_id, offset, value) do
    {step, alter} = pitch!("C5")

    %Note{
      id: Ecto.UUID.generate(),
      part_id: part_id,
      staff: :treble,
      offset: offset,
      value: value,
      step: step,
      alter: alter
    }
  end

  defp score(notes, ctx) do
    %{Score.new() | parts: ctx.parts, measures: [%{Measure.new() | notes: notes}]}
  end
end
