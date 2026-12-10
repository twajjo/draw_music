defmodule DrawMusic.Music.PartRangesTest do
  @moduledoc """
  Every edit keeps notes within their part's instrument's range (as it
  sounds), as it once kept them within the piano's; notes already outside
  it (saved before parts had ranges) are left alone.
  """
  use ExUnit.Case, async: true

  import DrawMusic.MusicHelpers

  alias DrawMusic.Music.{Context, Editing, Note, Part, Ranges, Score, Transpose}

  setup do
    flute = %{Part.new(73) | layout: :treble}
    %{ctx: %Context{}, flute: flute, score: %{Score.new(2) | parts: [flute]}}
  end

  test "a note below the flute's C4 is refused; C4 itself is not", ctx do
    assert {:error, :out_of_range} = place(ctx, "B3")
    assert {:ok, _score, _id} = place(ctx, "C4")
  end

  test "a viola refuses F6, above its E6" do
    viola = Part.new(41)
    score = %{Score.new(1) | parts: [viola]}
    at = %{part_id: viola.id, staff: :alto, offset: 0, value: :quarter}

    assert {:error, :out_of_range} =
             Editing.place_note(score, %Context{}, 0, placement("F6", at))
  end

  test "moving a note past the flute's range is refused", ctx do
    {:ok, score, id} = place(ctx, "D4")

    assert {:error, :out_of_range} = Editing.move_steps(score, ctx.ctx, [id], -2)
    assert {:ok, _score} = Editing.move_steps(score, ctx.ctx, [id], -1)
  end

  test "transposing the flute's C4 down a tone is refused", ctx do
    {:ok, score, _id} = place(ctx, "C4")

    assert {:error, :out_of_range} = Transpose.to_key(score, {0, :major}, {-2, :major}, :down)
  end

  test "an edit leaves notes already out of range alone", ctx do
    piano = %{ctx.flute | instrument: 0}
    {:ok, score, low_id} = place(%{ctx | score: %{ctx.score | parts: [piano]}}, "B3")
    # Saved before parts had ranges: the part has since become a flute.
    score = %{score | parts: [ctx.flute]}

    assert {:ok, score, other_id} = place(%{ctx | score: score}, "D5", 1)
    assert {:ok, score} = Editing.move_steps(score, ctx.ctx, [other_id], 1)
    assert low_id in for(m <- score.measures, n <- m.notes, do: n.id)
  end

  test "a time signature change leaves notes already out of range alone", ctx do
    piano = %{ctx.flute | instrument: 0}
    {:ok, score, _id} = place(%{ctx | score: %{ctx.score | parts: [piano]}}, "B3")
    score = %{score | parts: [ctx.flute]}
    three_four = %{ctx.ctx | time_num: 3}

    assert {:ok, _score} = Editing.rebar_to(score, ctx.ctx, three_four)
  end

  test "the notes outside their part's range are listed with their bars", ctx do
    piano = %{ctx.flute | instrument: 0}
    piano_ctx = %{ctx | score: %{ctx.score | parts: [piano]}}
    {:ok, score, _id} = place(piano_ctx, "D5")
    {:ok, score, low_id} = place(%{piano_ctx | score: score}, "B3", 1)

    assert [] = Ranges.outside(score)
    assert [{1, %Note{id: ^low_id}}] = Ranges.outside(%{score | parts: [ctx.flute]})
  end

  defp place(%{ctx: c, score: score, flute: flute}, spn, index \\ 0) do
    at = %{part_id: flute.id, staff: :treble, offset: 0, value: :quarter}
    Editing.place_note(score, c, index, placement(spn, at))
  end
end
