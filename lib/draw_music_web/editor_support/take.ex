defmodule DrawMusicWeb.EditorSupport.Take do
  @moduledoc """
  A recording as the browser sends it on Stop (`DrawMusicWeb.Editor.MidiRecorder`):
  each key as `[midi, on_ms, off_ms]`, timed from the take's start, which
  the server chose (`from_tick`). `parse/2` checks what the browser sent.
  """

  alias DrawMusic.Music.PlayedNote

  # More notes than anyone plays in a take; a longer list isn't a take.
  @max_notes 4000
  # A key may go down in the count-in (two bars at the slowest tempo is far
  # less); anything earlier isn't part of the take.
  @earliest_ms -to_timeout(minute: 10)
  # A take longer than this isn't practice but a forged payload, which
  # would grow the score by thousands of bars.
  @latest_ms to_timeout(minute: 30)

  @enforce_keys [:from_tick, :notes]
  defstruct [:from_tick, :notes]

  @type t() :: %__MODULE__{from_tick: non_neg_integer(), notes: [PlayedNote.t()]}

  @doc "The take a `take` event names, started at `from_tick`, or `:error`."
  @spec parse(map(), non_neg_integer()) :: {:ok, t()} | :error
  def parse(%{"notes" => notes}, from_tick)
      when is_list(notes) and length(notes) <= @max_notes do
    played = Enum.map(notes, &played/1)

    case Enum.all?(played) do
      true -> {:ok, %__MODULE__{from_tick: from_tick, notes: played}}
      false -> :error
    end
  end

  def parse(_params, _from_tick), do: :error

  defp played([midi, on_ms, off_ms])
       when midi in 0..127 and is_integer(on_ms) and is_integer(off_ms) and
              on_ms >= @earliest_ms and off_ms >= on_ms and off_ms <= @latest_ms do
    %PlayedNote{midi: midi, on_ms: on_ms, off_ms: off_ms}
  end

  defp played(_note), do: nil
end
