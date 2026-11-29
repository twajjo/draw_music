defmodule DrawMusic.Music.MeasureLock do
  @moduledoc """
  A run of locked measures: neighbouring measures that act as a wall for
  edits that move music in time (see `plans/measure-locks.md`). Nothing
  moves into, out of, or through the run:

    * an Insert edit inside the run shifts music only within it;
    * one before the run shifts music only up to the run's first bar line;
    * one after the run shifts music to the end of the piece, as without a
      lock.

  What would be pushed past a wall is refused, or with `overflow: :drop`
  dropped (`wall_at/4` gives the `DrawMusic.Music.Wall` for an edit). The
  lock belongs to the editing session (`DrawMusic.Music.Session`); it isn't
  saved.

  The run is kept as its measures' ids, which edits keep, so it stays on
  its music as bars are added or deleted, and through undo: the run is
  from the first to the last of its measures still in the score
  (`run/2`), so a bar added inside it joins it, and one deleted leaves it.

  Choosing (`toggle/3`) keeps the run one piece: a measure next to it
  joins it, a measure elsewhere starts a new run, and only a measure at
  either end can be unlocked.
  """

  alias DrawMusic.Music.{Context, Score, Timeline, Wall}

  @enforce_keys [:ids]
  defstruct [:ids, overflow: :refuse]

  @type overflow() :: :refuse | :drop
  @type t() :: %__MODULE__{ids: MapSet.t(Ecto.UUID.t()), overflow: overflow()}

  @typedoc "Where music may shift, in ticks: from the first tick up to (not including) the end."
  @type window() :: {from_tick :: non_neg_integer(), to_tick :: non_neg_integer()}

  @doc """
  The stretch music starting at `tick` belongs to, which moves keep it
  in: before the run (from the start to the run's first bar line), the run
  itself, or after it (from the run's end on: `to_tick` nil). Nil with no
  run, when music may go anywhere.
  """
  @spec bounds_at(t() | nil, Score.t(), Context.t(), non_neg_integer()) ::
          {non_neg_integer(), non_neg_integer() | nil} | nil
  def bounds_at(lock, %Score{} = score, %Context{} = ctx, tick) do
    case window(lock, score, ctx) do
      nil -> nil
      {from_tick, _to_tick} when tick < from_tick -> {0, from_tick}
      {_from_tick, to_tick} = run_window when tick < to_tick -> run_window
      {_from_tick, to_tick} -> {to_tick, nil}
    end
  end

  @doc "Whether measure `index` of `score` is in the run."
  @spec locked?(t() | nil, Score.t(), non_neg_integer()) :: boolean()
  def locked?(lock, %Score{} = score, index) do
    case run(lock, score) do
      {first, last} -> index in first..last
      nil -> false
    end
  end

  @doc """
  The run's first and last measure indexes in `score`: from the first to
  the last of its measures still there. Nil with no lock, or when all of
  its measures are gone.
  """
  @spec run(t() | nil, Score.t()) :: {non_neg_integer(), non_neg_integer()} | nil
  def run(nil, _score), do: nil

  def run(%__MODULE__{ids: ids}, %Score{measures: measures}) do
    indexes = for {measure, index} <- Enum.with_index(measures), measure.id in ids, do: index
    if indexes == [], do: nil, else: Enum.min_max(indexes)
  end

  @doc "The run with what happens to music pushed past a wall."
  @spec set_overflow(t(), overflow()) :: t()
  def set_overflow(%__MODULE__{} = lock, overflow) when overflow in [:refuse, :drop],
    do: %{lock | overflow: overflow}

  @doc """
  The lock after measure `index`'s lock is clicked: a first lock starts
  the run; a measure next to it joins; one elsewhere starts a new run
  (keeping the overflow choice); a measure at either end leaves it, and the
  last one leaves no lock. A measure in the middle can't be unlocked:
  `{:error, :middle_of_run}`.
  """
  @spec toggle(t() | nil, Score.t(), non_neg_integer()) ::
          {:ok, t() | nil} | {:error, :middle_of_run}
  def toggle(lock, %Score{} = score, index) do
    with {:ok, new_run} <- toggled(run(lock, score), index) do
      {:ok, put_run(lock, score, new_run)}
    end
  end

  @doc """
  The wall for an edit starting at `tick`: at the run's end if it starts
  in the run, at the run's first bar line if it starts before it, and none
  after the run or with no lock.
  """
  @spec wall_at(t() | nil, Score.t(), Context.t(), non_neg_integer()) :: Wall.t() | nil
  def wall_at(lock, %Score{} = score, %Context{} = ctx, tick) do
    case window_at(lock, score, ctx, tick) do
      {_from_tick, to_tick} -> %Wall{at_tick: to_tick, overflow: lock.overflow}
      nil -> nil
    end
  end

  @doc "The run in ticks: from its first bar's start to its last bar's end; nil with no run."
  @spec window(t() | nil, Score.t(), Context.t()) :: window() | nil
  def window(lock, %Score{} = score, %Context{} = ctx) do
    case run(lock, score) do
      {first, last} ->
        bars = Timeline.bars(score, ctx)
        {from_tick, _capacity} = Enum.at(bars, first)
        {last_start, last_capacity} = Enum.at(bars, last)
        {from_tick, last_start + last_capacity}

      nil ->
        nil
    end
  end

  @doc """
  Where an edit starting at `tick` may shift music: the run if it starts
  in the run, up to the run's first bar line if it starts before it, and
  nil (no limit: to the end of the piece) after the run or with no lock.
  """
  @spec window_at(t() | nil, Score.t(), Context.t(), non_neg_integer()) :: window() | nil
  def window_at(lock, %Score{} = score, %Context{} = ctx, tick) do
    case window(lock, score, ctx) do
      {from_tick, _to_tick} when tick < from_tick -> {0, from_tick}
      {_from_tick, to_tick} = run_window when tick < to_tick -> run_window
      _after_or_none -> nil
    end
  end

  defp put_run(_lock, _score, nil), do: nil

  defp put_run(lock, %Score{measures: measures}, {first, last}) do
    ids = measures |> Enum.slice(first..last) |> MapSet.new(& &1.id)
    %__MODULE__{ids: ids, overflow: if(lock, do: lock.overflow, else: :refuse)}
  end

  # The run's indexes after clicking `index`'s lock.
  defp toggled(nil, index), do: {:ok, {index, index}}
  defp toggled({index, index}, index), do: {:ok, nil}
  defp toggled({index, last}, index), do: {:ok, {index + 1, last}}
  defp toggled({first, index}, index), do: {:ok, {first, index - 1}}
  defp toggled({first, last}, index) when index == first - 1, do: {:ok, {index, last}}
  defp toggled({first, last}, index) when index == last + 1, do: {:ok, {first, index}}

  defp toggled({first, last}, index) when index > first and index < last,
    do: {:error, :middle_of_run}

  defp toggled(_run, index), do: {:ok, {index, index}}
end
