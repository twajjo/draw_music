defmodule DrawMusicWeb.EditorSupport.KeysPlayed do
  @moduledoc """
  Keys played together on a MIDI keyboard, as the browser reports them for
  entry (`DrawMusicWeb.EditorSupport.KeyEntry`): the MIDI note numbers,
  and how long they were held, when the length is taken from that.
  `parse/1` checks what the browser sent.
  """

  # More keys than two hands can press is not a chord anyone played.
  @max_keys 20

  @enforce_keys [:midis]
  defstruct [:midis, :held_ms]

  @type t() :: %__MODULE__{midis: [0..127, ...], held_ms: non_neg_integer() | nil}

  @doc "The keys a `play_keys` event names, or `:error` for anything malformed."
  @spec parse(map()) :: {:ok, t()} | :error
  def parse(%{"notes" => [_ | _] = midis} = params) when length(midis) <= @max_keys do
    with true <- Enum.all?(midis, &(is_integer(&1) and &1 in 0..127)),
         {:ok, held_ms} <- held_ms(params["held_ms"]) do
      {:ok, %__MODULE__{midis: midis, held_ms: held_ms}}
    else
      _ -> :error
    end
  end

  def parse(_params), do: :error

  defp held_ms(nil), do: {:ok, nil}
  defp held_ms(held_ms) when is_integer(held_ms) and held_ms >= 0, do: {:ok, held_ms}
  defp held_ms(_held_ms), do: :error
end
