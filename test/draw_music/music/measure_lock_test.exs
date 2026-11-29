defmodule DrawMusic.Music.MeasureLockTest do
  use ExUnit.Case, async: true

  alias DrawMusic.Music.{Context, Editing, MeasureLock, Score, Wall}

  @ctx %Context{}

  # A lock on measures `first` to `last` of `score`, chosen by clicking.
  defp locked(score, first, last) do
    Enum.reduce(first..last, nil, fn index, lock ->
      {:ok, lock} = MeasureLock.toggle(lock, score, index)
      lock
    end)
  end

  setup do
    %{score: Score.new(8)}
  end

  describe "toggle/3 keeps the run one piece" do
    test "a first lock starts the run, and a neighbour on either side joins it",
         %{score: score} do
      {:ok, lock} = MeasureLock.toggle(nil, score, 3)
      assert MeasureLock.run(lock, score) == {3, 3}

      {:ok, lock} = MeasureLock.toggle(lock, score, 4)
      {:ok, lock} = MeasureLock.toggle(lock, score, 2)
      assert MeasureLock.run(lock, score) == {2, 4}
    end

    test "a lock elsewhere starts a new run, keeping the overflow choice", %{score: score} do
      lock = score |> locked(2, 4) |> MeasureLock.set_overflow(:drop)
      {:ok, lock} = MeasureLock.toggle(lock, score, 7)

      assert MeasureLock.run(lock, score) == {7, 7}
      assert lock.overflow == :drop
    end

    test "only a measure at either end can be unlocked", %{score: score} do
      lock = locked(score, 2, 4)

      assert {:ok, shorter} = MeasureLock.toggle(lock, score, 2)
      assert MeasureLock.run(shorter, score) == {3, 4}
      assert {:ok, shorter} = MeasureLock.toggle(lock, score, 4)
      assert MeasureLock.run(shorter, score) == {2, 3}
      assert MeasureLock.toggle(lock, score, 3) == {:error, :middle_of_run}
    end

    test "unlocking the run's only measure leaves no lock", %{score: score} do
      assert MeasureLock.toggle(locked(score, 5, 5), score, 5) == {:ok, nil}
    end
  end

  test "locked?/3 is true within the run", %{score: score} do
    lock = locked(score, 2, 4)

    refute MeasureLock.locked?(nil, score, 0)
    assert MeasureLock.locked?(lock, score, 2)
    assert MeasureLock.locked?(lock, score, 4)
    refute MeasureLock.locked?(lock, score, 5)
  end

  describe "the run stays on its music" do
    test "bars added before it move it on; a bar added inside it joins it", %{score: score} do
      lock = locked(score, 2, 4)

      {:ok, before} = Editing.insert_measure(score, @ctx, 0)
      assert MeasureLock.run(lock, before) == {3, 5}

      {:ok, inside} = Editing.insert_measure(score, @ctx, 3)
      assert MeasureLock.run(lock, inside) == {2, 5}
    end

    test "a bar deleted before it moves it back; a locked bar deleted leaves it",
         %{score: score} do
      lock = locked(score, 2, 4)

      {:ok, before} = Editing.delete_measure(score, @ctx, 0)
      assert MeasureLock.run(lock, before) == {1, 3}

      {:ok, inside} = Editing.delete_measure(score, @ctx, 4)
      assert MeasureLock.run(lock, inside) == {2, 3}
    end

    test "with all its bars deleted, there is no run", %{score: score} do
      lock = locked(score, 7, 7)
      {:ok, shorter} = Editing.delete_measure(score, @ctx, 7)

      assert MeasureLock.run(lock, shorter) == nil
      assert MeasureLock.wall_at(lock, shorter, @ctx, 0) == nil
    end
  end

  describe "the windows and walls an edit meets" do
    # 4/4 bars of 3840 ticks; the run is bars 1 and 2.
    test "window/3 is the run in ticks", %{score: score} do
      assert MeasureLock.window(locked(score, 1, 2), score, @ctx) == {3840, 11_520}
      assert MeasureLock.window(nil, score, @ctx) == nil
    end

    test "bounds_at/4: before the run, the run, after it; none without a lock",
         %{score: score} do
      lock = locked(score, 1, 2)

      assert MeasureLock.bounds_at(lock, score, @ctx, 960) == {0, 3840}
      assert MeasureLock.bounds_at(lock, score, @ctx, 5000) == {3840, 11_520}
      assert MeasureLock.bounds_at(lock, score, @ctx, 12_000) == {11_520, nil}
      assert MeasureLock.bounds_at(nil, score, @ctx, 960) == nil
    end

    test "inside the run, before it, and after it", %{score: score} do
      lock = score |> locked(1, 2) |> MeasureLock.set_overflow(:drop)

      assert MeasureLock.window_at(lock, score, @ctx, 5000) == {3840, 11_520}
      assert MeasureLock.window_at(lock, score, @ctx, 960) == {0, 3840}
      assert MeasureLock.window_at(lock, score, @ctx, 12_000) == nil

      assert MeasureLock.wall_at(lock, score, @ctx, 5000) == %Wall{
               at_tick: 11_520,
               overflow: :drop
             }

      assert MeasureLock.wall_at(lock, score, @ctx, 960) == %Wall{at_tick: 3840, overflow: :drop}
      assert MeasureLock.wall_at(lock, score, @ctx, 12_000) == nil
      assert MeasureLock.wall_at(nil, score, @ctx, 960) == nil
    end
  end
end
