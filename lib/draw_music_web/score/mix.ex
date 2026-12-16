defmodule DrawMusicWeb.Score.Mix do
  @moduledoc """
  The Mixer's settings while the editor is open: a `DrawMusicWeb.Score.PartMix`
  for each part that has been changed (the others are at the defaults,
  heard on their own instruments).
  For listening only; never saved, and exports ignore it.

  A part sounds when it isn't muted and, if any part is soloed, it is one
  of them.
  """

  alias DrawMusic.Music.Part
  alias DrawMusicWeb.Score.PartMix

  defstruct parts: %{}

  @type t :: %__MODULE__{parts: %{Ecto.UUID.t() => PartMix.t()}}

  @doc "Whether part `id` sounds in Play."
  @spec audible?(t(), Ecto.UUID.t() | nil) :: boolean()
  def audible?(%__MODULE__{} = mix, id) do
    %PartMix{muted?: muted?, solo?: solo?} = part(mix, id)
    not muted? and (solo? or not soloing?(mix))
  end

  @doc "The mix for the parts there are now: removed parts' settings drop out."
  @spec for_parts(t(), [Part.t()]) :: t()
  def for_parts(%__MODULE__{parts: parts}, score_parts) do
    %__MODULE__{parts: Map.take(parts, Enum.map(score_parts, & &1.id))}
  end

  @doc "The mix with every part of `parts` heard as `hear_as` (nil: each its own)."
  @spec hear_all_as(t(), [Part.t()], 0..127 | nil) :: t()
  def hear_all_as(%__MODULE__{} = mix, parts, hear_as) do
    Enum.reduce(parts, mix, fn %Part{id: id}, mix ->
      put(mix, id, %{part(mix, id) | hear_as: hear_as})
    end)
  end

  @doc """
  What `parts` are heard as, for the Mixer's All parts row: nil when each
  is on its own instrument, a GM program when all are on it, `:mixed`
  otherwise.
  """
  @spec hear_as(t(), [Part.t()]) :: 0..127 | nil | :mixed
  def hear_as(%__MODULE__{} = mix, parts) do
    case parts |> Enum.map(&part(mix, &1.id).hear_as) |> Enum.uniq() do
      [] -> nil
      [hear_as] -> hear_as
      _differ -> :mixed
    end
  end

  @doc "Nothing mixed: every part sounds at full volume."
  @spec new() :: t()
  def new, do: %__MODULE__{}

  @doc "Part `id`'s settings, the defaults if it has none."
  @spec part(t(), Ecto.UUID.t() | nil) :: PartMix.t()
  def part(%__MODULE__{parts: parts}, id), do: Map.get(parts, id, %PartMix{})

  @doc "The mix with part `id` set to `part_mix`."
  @spec put(t(), Ecto.UUID.t(), PartMix.t()) :: t()
  def put(%__MODULE__{parts: parts} = mix, id, %PartMix{} = part_mix) do
    %{mix | parts: Map.put(parts, id, part_mix)}
  end

  defp soloing?(%__MODULE__{parts: parts}) do
    Enum.any?(parts, fn {_id, %PartMix{solo?: solo?}} -> solo? end)
  end
end
