defmodule DrawMusic.DraftsTest do
  use ExUnit.Case, async: true

  alias DrawMusic.Drafts
  alias DrawMusic.Drafts.Store

  setup do
    table = :"drafts_#{System.unique_integer([:positive])}"
    %{table: table}
  end

  test "a draft is kept per user and page, replaced, and removed", %{table: table} do
    start_supervised!({Store, table: table, sweep_every_ms: :never})

    assert Drafts.fetch(table, {1, :new}) == :error

    :ok = Drafts.put(table, {1, :new}, :first)
    :ok = Drafts.put(table, {1, {:version, 7}}, :on_version)
    :ok = Drafts.put(table, {2, :new}, :someone_else)
    :ok = Drafts.put(table, {1, :new}, :second)

    assert Drafts.fetch(table, {1, :new}) == {:ok, :second}
    assert Drafts.fetch(table, {1, {:version, 7}}) == {:ok, :on_version}
    assert Drafts.fetch(table, {2, :new}) == {:ok, :someone_else}

    :ok = Drafts.delete(table, {1, :new})
    assert Drafts.fetch(table, {1, :new}) == :error
    assert Drafts.fetch(table, {2, :new}) == {:ok, :someone_else}
  end

  test "the sweep removes drafts left idle, and keeps those in use", %{table: table} do
    start_supervised!({Store, table: table, max_idle_ms: 0, sweep_every_ms: :never})
    :ok = Drafts.put(table, {1, :new}, :idle)

    assert Store.sweep(table) == 1
    assert Drafts.fetch(table, {1, :new}) == :error
  end

  test "drafts used within the idle time survive the sweep", %{table: table} do
    start_supervised!({Store, table: table, sweep_every_ms: :never})
    :ok = Drafts.put(table, {1, :new}, :recent)

    assert Store.sweep(table) == 0
    assert Drafts.fetch(table, {1, :new}) == {:ok, :recent}
  end

  test "the store sweeps on its own schedule", %{table: table} do
    pid = start_supervised!({Store, table: table, max_idle_ms: 0, sweep_every_ms: :never})
    :ok = Drafts.put(table, {1, :new}, :idle)

    send(pid, :sweep)
    _ = :sys.get_state(pid)

    assert Drafts.fetch(table, {1, :new}) == :error
  end
end
