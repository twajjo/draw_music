defmodule DrawMusic.Music.EditingWallTest do
  @moduledoc "Inserting and deleting time up to a wall (a locked run's edge)."
  use ExUnit.Case, async: true

  import DrawMusic.MusicHelpers

  alias DrawMusic.Music.{Context, Editing, Score, Wall}

  @ctx %Context{}
  @bar_ticks 3840

  # Bar 0: C4 D4 E4 F4 (quarters); bar 1: G4 half at the start.
  setup do
    score =
      Enum.reduce(
        [{0, 0, "C4"}, {0, 960, "D4"}, {0, 1920, "E4"}, {0, 2880, "F4"}],
        Score.new(2),
        fn
          {bar, offset, spn}, score ->
            {score, _id} =
              note!(score, @ctx, bar, spn, %{staff: :treble, offset: offset, value: :quarter})

            score
        end
      )

    {score, _id} = note!(score, @ctx, 1, "G4", %{staff: :treble, offset: 0, value: :half})
    %{score: score}
  end

  describe "insert_time/6" do
    test "without a wall, later music moves on to the end of the piece", %{score: score} do
      {:ok, moved} = Editing.insert_time(score, @ctx, 960, 960, {nil, :treble})
      assert {1, 960, "G4", :half, 0} in notes(moved)
    end

    test "with nothing pushed past it, the wall lets the insert through", %{score: score} do
      # Bar 1 has a half's room after G4; pushing it a quarter stays inside.
      wall = %Wall{at_tick: 2 * @bar_ticks}
      {:ok, moved} = Editing.insert_time(score, @ctx, @bar_ticks, 960, {nil, :treble}, wall)
      assert {1, 960, "G4", :half, 0} in notes(moved)
    end

    test "refusing: music pushed past the wall fails the edit", %{score: score} do
      wall = %Wall{at_tick: @bar_ticks}

      assert Editing.insert_time(score, @ctx, 960, 960, {nil, :treble}, wall) ==
               {:error, :locked_full}
    end

    test "dropping: what's pushed past the wall goes, and music after it stays",
         %{score: score} do
      wall = %Wall{at_tick: @bar_ticks, overflow: :drop}
      {:ok, moved} = Editing.insert_time(score, @ctx, 960, 960, {nil, :treble}, wall)

      assert notes(moved) == [
               {0, 0, "C4", :quarter, 0},
               {0, 1920, "D4", :quarter, 0},
               {0, 2880, "E4", :quarter, 0},
               {1, 0, "G4", :half, 0}
             ]
    end

    test "dropping cuts a note straddling the wall at it", %{score: score} do
      wall = %Wall{at_tick: @bar_ticks, overflow: :drop}
      {:ok, moved} = Editing.insert_time(score, @ctx, 960, 480, {nil, :treble}, wall)

      assert {0, 3360, "F4", :eighth, 0} in notes(moved)
      assert {1, 0, "G4", :half, 0} in notes(moved)
      refute Enum.any?(notes(moved), &match?({1, _offset, "F4", _value, _dots}, &1))
    end
  end

  describe "delete/4" do
    test "without a wall, later music closes the gap to the end", %{score: score} do
      {:ok, deleted} = Editing.delete(score, @ctx, [id_at(score, 0, 0)])
      assert {0, 2880, "G4", :quarter, 0} in notes(deleted)
    end

    test "with a wall, only music before it moves left; the freed time is rests",
         %{score: score} do
      wall = %Wall{at_tick: @bar_ticks}
      {:ok, deleted} = Editing.delete(score, @ctx, [id_at(score, 0, 0)], wall)

      assert notes(deleted) == [
               {0, 0, "D4", :quarter, 0},
               {0, 960, "E4", :quarter, 0},
               {0, 1920, "F4", :quarter, 0},
               {1, 0, "G4", :half, 0}
             ]

      assert Enum.any?(hd(deleted.measures).rests, &(&1.offset == 2880 and &1.staff == :treble))
    end
  end

  defp id_at(score, bar, offset) do
    Enum.find(Enum.at(score.measures, bar).notes, &(&1.offset == offset)).id
  end
end
