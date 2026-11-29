defmodule DrawMusic.Drafts.Store do
  @moduledoc """
  Owns the drafts' ETS table (`DrawMusic.Drafts`) and sweeps it: every
  `:sweep_every_ms` (an hour), drafts unused for `:max_idle_ms` (a day) are
  removed.

  The table is public, so the editors write their drafts straight into it
  rather than sending them here; it lives as long as this process.

  Options: `:table` (the table's name, also this process's),
  `:max_idle_ms` and `:sweep_every_ms` (`:never` turns the timed sweep
  off).
  """

  use GenServer

  alias DrawMusic.Drafts.StoreState

  @default_table :draw_music_drafts
  @one_hour_ms to_timeout(hour: 1)
  @one_day_ms to_timeout(day: 1)

  @doc "The application's table, which `DrawMusic.Drafts` uses by default."
  @spec default_table() :: atom()
  def default_table, do: @default_table

  @doc "The clock drafts are stamped with."
  @spec now_ms() :: integer()
  def now_ms, do: System.monotonic_time(:millisecond)

  @spec start_link(keyword()) :: GenServer.on_start()
  def start_link(opts) do
    table = Keyword.get(opts, :table, @default_table)
    GenServer.start_link(__MODULE__, Keyword.put(opts, :table, table), name: table)
  end

  @doc "Removes the drafts idle for `:max_idle_ms` or longer, now; answers how many went."
  @spec sweep(atom()) :: non_neg_integer()
  def sweep(table \\ @default_table), do: GenServer.call(table, :sweep)

  @impl true
  def handle_call(:sweep, _from, state), do: {:reply, sweep_idle(state), state}

  @impl true
  def handle_info(:sweep, state) do
    sweep_idle(state)
    schedule_sweep(state.sweep_every_ms)
    {:noreply, state}
  end

  @impl true
  def init(opts) do
    table = Keyword.fetch!(opts, :table)

    :ets.new(table, [:named_table, :set, :public, read_concurrency: true, write_concurrency: true])

    state = %StoreState{
      table: table,
      max_idle_ms: Keyword.get(opts, :max_idle_ms, @one_day_ms),
      sweep_every_ms: Keyword.get(opts, :sweep_every_ms, @one_hour_ms)
    }

    schedule_sweep(state.sweep_every_ms)
    {:ok, state}
  end

  defp schedule_sweep(:never), do: :ok
  defp schedule_sweep(every_ms), do: Process.send_after(self(), :sweep, every_ms)

  # Rows are {key, draft, touched_at_ms}: delete those touched at or before
  # the cutoff.
  defp sweep_idle(%StoreState{table: table, max_idle_ms: max_idle_ms}) do
    cutoff_ms = now_ms() - max_idle_ms
    :ets.select_delete(table, [{{:_, :_, :"$1"}, [{:"=<", :"$1", cutoff_ms}], [true]}])
  end
end
