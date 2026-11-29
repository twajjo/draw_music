defmodule DrawMusic.Music.Wall do
  @moduledoc """
  A limit to how far an edit may move music in time: nothing moves across
  tick `at_tick`. Music that would be pushed past it is refused
  (`overflow: :refuse`, the edit fails with `:locked_full`) or dropped
  (`:drop`, cut at the wall). Set by a run of locked measures
  (`DrawMusic.Music.MeasureLock`) for `Editing.insert_time/6` and
  `Editing.delete/4`.
  """

  @enforce_keys [:at_tick]
  defstruct [:at_tick, overflow: :refuse]

  @type t() :: %__MODULE__{at_tick: non_neg_integer(), overflow: :refuse | :drop}
end
