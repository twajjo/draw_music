defmodule DrawMusicWeb.Editor.Messages do
  @moduledoc """
  What the editor tells the user when an edit is refused, by the reason
  `DrawMusic.Music.Editing` (or a tempo or menu action) gives.
  """

  @messages %{
    measure_full: "That bar is full",
    overlap: "Something is already there",
    duplicate: "That note is already there",
    out_of_range: "That would go outside the instrument's range",
    not_tieable: "Only touching notes of the same pitch can be tied",
    last_measure: "A score needs at least one bar",
    unrepresentable: "That length can't be written as one note",
    no_such_measure: "That bar no longer exists",
    before_start: "That would move before the start",
    not_found: "That note no longer exists",
    pickup_bar: "Remove the pickup in the score settings first",
    past_end: "That's past the end of the score",
    invalid_tempo: "A rit. or accel. has to end after it starts",
    same_tempo: "A rit. or accel. has to reach a different tempo",
    opening_beat: "The opening tempo is set in Score settings",
    locked_edge: "Locked measures keep their music in, and other music out",
    nothing_played: "Nothing was played in that take",
    no_parts: "A score keeps at least one part",
    too_many_parts: "A score has at most 16 parts",
    locked_full:
      "Not enough room: that would push music past locked measures (right-click a lock to drop what doesn't fit)"
  }

  @doc """
  What to tell the user when an edit is refused for `reason`: an atom, or
  a parts change's reason (`DrawMusic.Music.Editing.Parts.error/0`).
  """
  @spec refused(atom() | tuple()) :: String.t()
  def refused({:out_of_range, count, bars}) do
    "#{count} #{plural(count, "note would", "notes would")} be outside " <>
      "#{plural(count, "its part's range", "their parts' ranges")}, #{in_bars(bars)}"
  end

  def refused({:no_free_voice, bars}) do
    "No free voice for the other staff's notes #{in_bars(bars)}: " <>
      "make room there first, or keep both staves"
  end

  def refused(reason), do: Map.get(@messages, reason, "That can't be done here")

  defp in_bars({bar, bar}), do: "in bar #{bar}"
  defp in_bars({first, last}), do: "in bars #{first}–#{last}"

  defp plural(1, one, _many), do: one
  defp plural(_count, _one, many), do: many
end
