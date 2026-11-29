defmodule DrawMusic.Music.MeasureLockTest do
  use ExUnit.Case, async: true

  alias DrawMusic.Music.{Context, MeasureLock, Timeline}

  defp run(first, last), do: %MeasureLock{first: first, last: last}

  describe "toggle/2 keeps the run one piece" do
    test "a first lock starts the run, and a neighbour on either side joins it" do
      assert {:ok, run(3, 3)} == MeasureLock.toggle(nil, 3)
      assert {:ok, run(3, 4)} == MeasureLock.toggle(run(3, 3), 4)
      assert {:ok, run(2, 4)} == MeasureLock.toggle(run(3, 4), 2)
    end

    test "a lock elsewhere starts a new run, keeping the overflow choice" do
      lock = %{run(2, 4) | overflow: :drop}
      assert {:ok, %MeasureLock{first: 7, last: 7, overflow: :drop}} = MeasureLock.toggle(lock, 7)
    end

    test "only a measure at either end can be unlocked" do
      assert {:ok, run(3, 4)} == MeasureLock.toggle(run(2, 4), 2)
      assert {:ok, run(2, 3)} == MeasureLock.toggle(run(2, 4), 4)
      assert {:error, :middle_of_run} == MeasureLock.toggle(run(2, 4), 3)
    end

    test "unlocking the run's only measure leaves no run" do
      assert {:ok, nil} == MeasureLock.toggle(run(5, 5), 5)
    end
  end

  test "locked?/2 is true within the run" do
    refute MeasureLock.locked?(nil, 0)
    assert MeasureLock.locked?(run(2, 4), 2)
    assert MeasureLock.locked?(run(2, 4), 4)
    refute MeasureLock.locked?(run(2, 4), 5)
  end

  test "set_overflow/2 chooses refusing or dropping" do
    assert %MeasureLock{overflow: :drop} = MeasureLock.set_overflow(run(1, 1), :drop)
  end

  describe "adding and deleting bars keeps the run on its music" do
    test "a bar added before the run moves it on; inside it, the run grows" do
      assert MeasureLock.measure_inserted(run(2, 4), 0) == run(3, 5)
      assert MeasureLock.measure_inserted(run(2, 4), 2) == run(3, 5)
      assert MeasureLock.measure_inserted(run(2, 4), 3) == run(2, 5)
      assert MeasureLock.measure_inserted(run(2, 4), 5) == run(2, 4)
      assert MeasureLock.measure_inserted(nil, 0) == nil
    end

    test "a bar deleted before the run moves it back; inside it, the run shrinks" do
      assert MeasureLock.measure_deleted(run(2, 4), 0) == run(1, 3)
      assert MeasureLock.measure_deleted(run(2, 4), 3) == run(2, 3)
      assert MeasureLock.measure_deleted(run(2, 4), 6) == run(2, 4)
      assert MeasureLock.measure_deleted(run(2, 2), 2) == nil
    end
  end

  describe "the windows an edit may shift music in" do
    setup do
      # Four 4/4 bars of 3840 ticks.
      %{bars: Timeline.bars(4, %Context{})}
    end

    test "window/2 is the run in ticks", %{bars: bars} do
      assert MeasureLock.window(run(1, 2), bars) == {3840, 11_520}
    end

    test "window_at/3: the run inside it, up to it before it, no limit after it",
         %{bars: bars} do
      lock = run(1, 2)

      assert MeasureLock.window_at(lock, bars, 5000) == {3840, 11_520}
      assert MeasureLock.window_at(lock, bars, 960) == {0, 3840}
      assert MeasureLock.window_at(lock, bars, 12_000) == nil
      assert MeasureLock.window_at(nil, bars, 960) == nil
    end
  end
end
