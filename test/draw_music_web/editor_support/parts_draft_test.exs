defmodule DrawMusicWeb.EditorSupport.PartsDraftTest do
  @moduledoc """
  The parts dialog's working list: added, removed, reordered and changed
  parts, before Apply.
  """
  use ExUnit.Case, async: true

  alias DrawMusic.Music.{Measure, Note, Part, Score}
  alias DrawMusicWeb.EditorSupport.PartsDraft

  setup do
    flute = Part.new(73)
    viola = Part.new(41)
    piano = Part.grand(0)
    %{flute: flute, viola: viola, piano: piano, draft: PartsDraft.new([flute, viola, piano], [])}
  end

  test "Add appends a piano part, numbered if its name is taken", ctx do
    draft = PartsDraft.add(ctx.draft)

    assert [_flute, _viola, _piano, %Part{instrument: 0, layout: :grand} = added] = draft.parts
    assert added.name == "Acoustic Grand Piano 2"
  end

  test "Add stops at 16 parts" do
    draft = PartsDraft.new(for(_ <- 1..16, do: Part.new(73)), [])

    assert length(PartsDraft.add(draft).parts) == 16
  end

  test "a part moves up and down, and not past either end", ctx do
    assert ids(PartsDraft.move(ctx.draft, ctx.viola.id, :up)) ==
             ids([ctx.viola, ctx.flute, ctx.piano])

    assert ids(PartsDraft.move(ctx.draft, ctx.viola.id, :down)) ==
             ids([ctx.flute, ctx.piano, ctx.viola])

    assert PartsDraft.move(ctx.draft, ctx.flute.id, :up) == ctx.draft
  end

  test "a silent part is removed at once; one with notes asks first", ctx do
    draft = PartsDraft.new(ctx.draft.parts, [ctx.viola.id])

    assert ids(PartsDraft.remove(draft, ctx.flute.id)) == ids([ctx.viola, ctx.piano])

    asking = PartsDraft.remove(draft, ctx.viola.id)
    assert asking.removing == ctx.viola.id
    assert length(asking.parts) == 3
    assert ids(PartsDraft.confirm_remove(asking)) == ids([ctx.flute, ctx.piano])
    assert PartsDraft.keep(asking).removing == nil
  end

  test "the last part can't be removed", ctx do
    draft = PartsDraft.new([ctx.flute], [])

    assert PartsDraft.remove(draft, ctx.flute.id) == draft
  end

  test "a new instrument brings its name, short name and staff", ctx do
    draft = change(ctx.draft, ctx.flute.id, "instrument", "68")

    assert %Part{instrument: 68, name: "Oboe", short_name: "Ob.", layout: :treble} =
             hd(draft.parts)
  end

  test "a name or staff the user set stays when the instrument changes", ctx do
    draft =
      ctx.draft
      |> change(ctx.flute.id, "name", "Solo")
      |> change(ctx.flute.id, "layout", "treble_8vb")
      |> change(ctx.flute.id, "instrument", "68")

    assert %Part{instrument: 68, name: "Solo", short_name: "Ob.", layout: :treble_8vb} =
             hd(draft.parts)
  end

  test "an empty short name means the name; an unknown staff or instrument is ignored", ctx do
    draft =
      ctx.draft
      |> change(ctx.flute.id, "short_name", "")
      |> change(ctx.flute.id, "layout", "percussion")
      |> change(ctx.flute.id, "instrument", "200")

    assert %Part{short_name: nil, layout: :treble, instrument: 73} = hd(draft.parts)
  end

  test "a blank name means the instrument's; a long one is cut to 60 characters", ctx do
    blank = change(ctx.draft, ctx.flute.id, "name", "   ")
    long = change(ctx.draft, ctx.flute.id, "name", String.duplicate("a", 100))

    assert hd(blank.parts).name == "Flute"
    assert String.length(hd(long.parts).name) == 60
  end

  test "values that aren't text, and params that aren't a map, change nothing", ctx do
    assert change(ctx.draft, ctx.flute.id, "instrument", %{"x" => 1}) == ctx.draft
    assert change(ctx.draft, ctx.flute.id, "name", %{"x" => 1}) == ctx.draft
    assert PartsDraft.change(ctx.draft, "zz", ["parts", ctx.flute.id, "name"]) == ctx.draft
  end

  test "the parts that have notes", ctx do
    note = %Note{id: Ecto.UUID.generate(), part_id: ctx.viola.id, staff: :alto, step: 28}
    score = %{Score.new() | parts: ctx.draft.parts, measures: [%{Measure.new() | notes: [note]}]}

    assert PartsDraft.sounding(score) == MapSet.new([ctx.viola.id])
  end

  defp change(draft, id, field, value) do
    PartsDraft.change(draft, %{id => %{field => value}}, ["parts", id, field])
  end

  defp ids(%PartsDraft{parts: parts}), do: ids(parts)
  defp ids(parts), do: Enum.map(parts, & &1.id)
end
