defmodule DrawMusic.Drafts.StoreState do
  @moduledoc """
  `DrawMusic.Drafts.Store`'s state: its table, how long a draft may sit
  unused before it is swept out, and how often it sweeps.
  """

  @enforce_keys [:table, :max_idle_ms, :sweep_every_ms]
  defstruct [:table, :max_idle_ms, :sweep_every_ms]

  @type t() :: %__MODULE__{
          table: atom(),
          max_idle_ms: integer(),
          sweep_every_ms: pos_integer() | :never
        }
end
