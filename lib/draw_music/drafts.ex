defmodule DrawMusic.Drafts do
  @moduledoc """
  Unsaved work, kept on the server so a reload doesn't lose it: one draft
  per user and page (`t:key/0`), in memory only. A server restart loses
  them all, which is accepted (see `plans/draft-store.md`); nothing here
  reaches the library.

  The table is owned by `DrawMusic.Drafts.Store`, which also sweeps out
  drafts left idle. Callers read and write it directly, so a long score is
  copied once, into the table, not through a process's mailbox.

  Every function takes the table as an optional first argument; the
  application's is the default, and tests start their own.
  """

  alias DrawMusic.Drafts.Store

  @typedoc "Whose draft, and on which page: the main page's new piece, or a saved version."
  @type key() :: {user_id :: pos_integer(), :new | {:version, pos_integer()}}

  @doc "Removes the draft under `key`, if there is one."
  @spec delete(atom(), key()) :: :ok
  def delete(table \\ Store.default_table(), key) do
    :ets.delete(table, key)
    :ok
  end

  @doc "The draft under `key`."
  @spec fetch(atom(), key()) :: {:ok, term()} | :error
  def fetch(table \\ Store.default_table(), key) do
    case :ets.lookup(table, key) do
      [{^key, draft, _touched_at_ms}] -> {:ok, draft}
      [] -> :error
    end
  end

  @doc "Keeps `draft` under `key`, replacing any before it, and marks it as just used."
  @spec put(atom(), key(), term()) :: :ok
  def put(table \\ Store.default_table(), key, draft) do
    :ets.insert(table, {key, draft, Store.now_ms()})
    :ok
  end
end
