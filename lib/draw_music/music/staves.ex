defmodule DrawMusic.Music.Staves do
  @moduledoc """
  A score's staves. A staff is named by its part and its kind within the
  part: `{part_id, :treble}`. A one-part grand score has two,
  `{p, :treble}` and `{p, :bass}`; a flute and piano score three, the
  flute's above the piano's (see `plans/parts-arrangements.md`).

  Every note and rest has a part (`DrawMusic.Music.Score.with_parts/2`
  gives one to those saved before parts), so `of_event/1` always names a
  staff of the score.
  """

  alias DrawMusic.Music.{Note, Part, Rest, Score}

  @kinds Map.new(Part.staff_kinds(), &{Atom.to_string(&1), &1})

  @typedoc "A staff: its part's id and its kind within the part."
  @type t :: {Ecto.UUID.t(), Part.staff_kind()}

  @doc "The id of the score's first part; nil for a score without parts yet."
  @spec first_part_id(Score.t()) :: Ecto.UUID.t() | nil
  def first_part_id(%Score{parts: [%Part{id: id} | _others]}), do: id
  def first_part_id(%Score{parts: []}), do: nil

  @doc """
  The score's staves, top to bottom: each part's, in score order. A score
  without parts yet (one being built, before `Score.with_parts/2`) is a
  grand staff whose notes have no part: `{nil, :treble}` and
  `{nil, :bass}`.
  """
  @spec of(Score.t()) :: [t() | {nil, Part.staff_kind()}]
  def of(%Score{parts: []}), do: [{nil, :treble}, {nil, :bass}]

  def of(%Score{parts: parts}) do
    for %Part{id: id} = part <- parts, staff <- Part.staves(part), do: {id, staff}
  end

  @doc """
  A staff named as text, `"<part id>:<kind>"` (the part left empty for a
  score without parts yet): how the editor's browser names it.
  """
  @spec key(t() | {nil, Part.staff_kind()}) :: String.t()
  def key({part_id, kind}), do: "#{part_id}:#{kind}"

  @doc "The staff a note or rest is on."
  @spec of_event(Note.t() | Rest.t()) :: t()
  def of_event(%{part_id: part_id, staff: staff}), do: {part_id, staff}

  @doc """
  The staff `key/1` names, or `:error` for text that names none (any
  string from a browser is safe: kinds are matched, never made into atoms).
  """
  @spec parse_key(term()) :: {:ok, t() | {nil, Part.staff_kind()}} | :error
  def parse_key(key) when is_binary(key) do
    with [part, kind] <- String.split(key, ":"),
         {:ok, kind} <- Map.fetch(@kinds, kind),
         {:ok, part_id} <- part_id(part) do
      {:ok, {part_id, kind}}
    else
      _invalid -> :error
    end
  end

  def parse_key(_key), do: :error

  defp part_id(""), do: {:ok, nil}
  defp part_id(part), do: Ecto.UUID.cast(part)
end
