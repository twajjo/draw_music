defmodule DrawMusic.Music.MeasureLock do
  @moduledoc """
  A run of locked measures: neighbouring measures `first` to `last`
  (indexes, both included) that act as a wall for edits that move music in
  time (see `plans/measure-locks.md`). Nothing moves into, out of, or
  through the run:

    * an Insert edit inside the run shifts music only within it;
    * one before the run shifts music only up to the run's first bar line;
    * one after the run shifts music to the end of the piece, as without a
      lock.

  What would be pushed past a wall is refused, or with `overflow: :drop`
  dropped. The lock belongs to the editing session (`DrawMusic.Music.Session`);
  it isn't saved.

  Choosing (`toggle/2`) keeps the run one piece: a measure next to it joins
  it, a measure elsewhere starts a new run, and only a measure at either end
  can be unlocked. Adding or deleting bars keeps the run on its music
  (`measure_inserted/2`, `measure_deleted/2`).
  """

  alias DrawMusic.Music.Timeline

  @enforce_keys [:first, :last]
  defstruct [:first, :last, overflow: :refuse]

  @type overflow() :: :refuse | :drop
  @type t() :: %__MODULE__{
          first: non_neg_integer(),
          last: non_neg_integer(),
          overflow: overflow()
        }

  @typedoc "Where music may shift, in ticks: from the first tick up to (not including) the end."
  @type window() :: {from_tick :: non_neg_integer(), to_tick :: non_neg_integer()}

  @doc "Whether measure `index` is in the run."
  @spec locked?(t() | nil, non_neg_integer()) :: boolean()
  def locked?(nil, _index), do: false
  def locked?(%__MODULE__{first: first, last: last}, index), do: index in first..last

  @doc """
  The run after a bar is deleted at `index`: bars after it move back one;
  a locked bar leaves the run, which goes when its last bar does.
  """
  @spec measure_deleted(t() | nil, non_neg_integer()) :: t() | nil
  def measure_deleted(nil, _index), do: nil
  def measure_deleted(%__MODULE__{first: index, last: index}, index), do: nil

  def measure_deleted(%__MODULE__{first: first, last: last} = lock, index) do
    cond do
      index < first -> %{lock | first: first - 1, last: last - 1}
      index <= last -> %{lock | last: last - 1}
      true -> lock
    end
  end

  @doc """
  The run after a bar is added at `index` (the bar there, and those after
  it, move on one): a bar added inside the run, after its first bar, joins it.
  """
  @spec measure_inserted(t() | nil, non_neg_integer()) :: t() | nil
  def measure_inserted(nil, _index), do: nil

  def measure_inserted(%__MODULE__{first: first, last: last} = lock, index) do
    cond do
      index <= first -> %{lock | first: first + 1, last: last + 1}
      index <= last -> %{lock | last: last + 1}
      true -> lock
    end
  end

  @doc "The run with what happens to music pushed past a wall."
  @spec set_overflow(t(), overflow()) :: t()
  def set_overflow(%__MODULE__{} = lock, overflow) when overflow in [:refuse, :drop],
    do: %{lock | overflow: overflow}

  @doc """
  The run after measure `index`'s lock is clicked: a first lock starts the
  run; a measure next to it joins; one elsewhere starts a new run (keeping
  the overflow choice); a measure at either end leaves it, and the last
  one leaves no run. A measure in the middle can't be unlocked:
  `{:error, :middle_of_run}`.
  """
  @spec toggle(t() | nil, non_neg_integer()) :: {:ok, t() | nil} | {:error, :middle_of_run}
  def toggle(nil, index), do: {:ok, %__MODULE__{first: index, last: index}}
  def toggle(%__MODULE__{first: index, last: index}, index), do: {:ok, nil}
  def toggle(%__MODULE__{first: index} = lock, index), do: {:ok, %{lock | first: index + 1}}
  def toggle(%__MODULE__{last: index} = lock, index), do: {:ok, %{lock | last: index - 1}}

  def toggle(%__MODULE__{first: first, last: last} = lock, index) do
    cond do
      index == first - 1 -> {:ok, %{lock | first: index}}
      index == last + 1 -> {:ok, %{lock | last: index}}
      index in first..last -> {:error, :middle_of_run}
      true -> {:ok, %{lock | first: index, last: index}}
    end
  end

  @doc """
  The run in ticks, over `bars` (`Timeline.bars/2`): from its first bar's
  start to its last bar's end.
  """
  @spec window(t(), [Timeline.bar()]) :: window()
  def window(%__MODULE__{first: first, last: last}, bars) do
    {from_tick, _capacity} = Enum.at(bars, first)
    {last_start, last_capacity} = Enum.at(bars, last)
    {from_tick, last_start + last_capacity}
  end

  @doc """
  Where an edit starting at `tick` may shift music: the run if it starts
  in the run, up to the run's first bar line if it starts before it, and
  nil (no limit: to the end of the piece) after the run or with no lock.
  """
  @spec window_at(t() | nil, [Timeline.bar()], non_neg_integer()) :: window() | nil
  def window_at(nil, _bars, _tick), do: nil

  def window_at(%__MODULE__{} = lock, bars, tick) do
    {from_tick, to_tick} = window(lock, bars)

    cond do
      tick < from_tick -> {0, from_tick}
      tick < to_tick -> {from_tick, to_tick}
      true -> nil
    end
  end
end
