defmodule DrawMusic.Engraving.StaffStack do
  @moduledoc """
  A score's staves stacked down a system, top to bottom in score order
  (`DrawMusic.Music.Staves.of/1`): each a `DrawMusic.Engraving.StaffPlace`.
  The first staff's top line is at 0. A part's own staves (a grand staff's
  treble and bass) are 8 staff spaces apart, and parts 10 apart, so the eye
  groups each part's staves (see `plans/parts-arrangements.md`).

  A one-part grand score stacks as the grand staff always has: treble at
  0, bass 12 spaces down.
  """

  alias DrawMusic.Engraving.{Staff, StaffPlace}
  alias DrawMusic.Music.Staves

  # Spaces between one staff's bottom line and the next staff's top line.
  @within_part 8
  @between_parts 10

  @type t :: [StaffPlace.t()]

  @doc "y of the last staff's bottom line: the stack's height."
  @spec bottom(t()) :: number()
  def bottom(stack), do: List.last(stack).top + Staff.height()

  @doc "The places of `staves`, stacked."
  @spec new([Staves.t()]) :: t()
  def new(staves) do
    staves
    |> Enum.map_reduce(nil, fn {part_id, _kind} = staff, above ->
      top = top_below(above, part_id)
      {%StaffPlace{staff: staff, top: top}, {part_id, top}}
    end)
    |> elem(0)
  end

  @doc "Each part's span, from its first staff's top line to its last staff's bottom line."
  @spec part_spans(t()) :: [{number(), number()}]
  def part_spans(stack), do: Enum.map(parts(stack), &elem(&1, 1))

  @doc "Each part in the stack, top to bottom: its id and its span (`part_spans/1`)."
  @spec parts(t()) :: [{Ecto.UUID.t() | nil, {number(), number()}}]
  def parts(stack) do
    stack
    |> Enum.chunk_by(fn %StaffPlace{staff: {part_id, _kind}} -> part_id end)
    |> Enum.map(fn [%StaffPlace{staff: {part_id, _kind}} | _rest] = places ->
      {part_id, {hd(places).top, List.last(places).top + Staff.height()}}
    end)
  end

  @doc """
  The place of `staff` in the stack. A staff not in it (none should be)
  is drawn where its kind sits on the grand staff.
  """
  @spec place(t(), Staves.t()) :: StaffPlace.t()
  def place(stack, {_part_id, kind} = staff) do
    Enum.find(stack, &(&1.staff == staff)) || %StaffPlace{staff: staff, top: Staff.top(kind)}
  end

  @doc "The staves of the stack, top to bottom."
  @spec staves(t()) :: [Staves.t()]
  def staves(stack), do: Enum.map(stack, & &1.staff)

  # The top line of a staff of `part_id` below the staff `above` (its part
  # and top line); the first staff's is at 0.
  defp top_below(nil = _above, _part_id), do: 0
  defp top_below({part_id, top}, part_id), do: top + Staff.height() + @within_part
  defp top_below({_other_part, top}, _part_id), do: top + Staff.height() + @between_parts
end
