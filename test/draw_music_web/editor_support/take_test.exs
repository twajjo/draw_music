defmodule DrawMusicWeb.EditorSupport.TakeTest do
  use ExUnit.Case, async: true

  alias DrawMusic.Music.PlayedNote
  alias DrawMusicWeb.EditorSupport.Take

  test "a good take parses, from the tick it started at" do
    assert {:ok, %Take{from_tick: 3840, notes: notes}} =
             Take.parse(%{"notes" => [[60, -40, 400], [64, 500, 500]]}, 3840)

    assert notes == [
             %PlayedNote{midi: 60, on_ms: -40, off_ms: 400},
             %PlayedNote{midi: 64, on_ms: 500, off_ms: 500}
           ]
  end

  test "an empty take parses" do
    assert {:ok, %Take{notes: []}} = Take.parse(%{"notes" => []}, 0)
  end

  test "each bad field is refused" do
    for notes <- [
          [[60, 0.5, 400]],
          [[60, 400, 399]],
          [[128, 0, 400]],
          [[-1, 0, 400]],
          [[60, -600_001, 400]],
          [[60, 0, 1_800_001]],
          [[60, 0]],
          ["60"],
          List.duplicate([60, 0, 400], 4001)
        ] do
      assert Take.parse(%{"notes" => notes}, 0) == :error, inspect(notes, limit: 3)
    end

    assert Take.parse(%{}, 0) == :error
  end
end
