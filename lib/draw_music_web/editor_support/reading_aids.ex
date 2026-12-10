defmodule DrawMusicWeb.EditorSupport.ReadingAids do
  @moduledoc """
  The reading aids the editor draws on the score for a user who wants them
  (preferences on `DrawMusic.Accounts.User`), as `DrawMusicWeb.EditorSupport.ReadingAid`
  labels added to each system's items.

  The editor alone calls this, on its own copy of the engraving. Exports
  draw the engraving as it is, so sheet music never carries the aids.

  - `letter_staves`: at the start of each line of music, the letters of every
    staff's lines (treble E G B D F, bass G B D F A, alto F A C E G) and
    spaces (treble F A C E, bass A C E G, alto G B D F), by its own clef, in
    two small columns left of the staves; and middle C wherever a staff
    writes it on a ledger line (below the treble, above the bass). Where a
    staff writes middle C on the staff (alto, tenor, treble 8vb), its
    letter is already in the columns.
  - `show_note_names`: each selected note's name beside its head: its letter and
    accidental (G♯, B♭), with ♮ only where the score writes a natural. Every
    note is named, but drawn only while it is selected (`ReadingAid` `shown:
    :when_selected`), so selecting needs no new aids. With
    `note_names_in_edit_only` off, every note's name is drawn at all times.
  """

  alias DrawMusic.Accounts.User
  alias DrawMusic.Engraving.{Engraved, Glyph, Staff, StaffStack, System}
  alias DrawMusicWeb.EditorSupport.ReadingAid

  @letters ~w(C D E F G A B)
  @signs %{-2 => "𝄫", -1 => "♭", 1 => "♯", 2 => "𝄪"}
  # Middle C's step.
  @middle_c 28
  # The columns' x, left of the brace (at 0), within the editor's margin:
  # the lines' letters, the spaces' further right, middle C between them.
  @line_x -2.3
  @space_x -1.3
  @middle_c_x -1.8
  # A note's name is centred this far right of its head's left edge (staff
  # spaces), clear of the head.
  @name_x 1.9

  @doc "The engraving with the user's reading aids added to its systems."
  @spec add(Engraved.t(), User.t()) :: Engraved.t()
  def add(%Engraved{systems: systems, staff_stack: stack} = engraved, %User{} = user) do
    %{engraved | systems: Enum.map(systems, &with_aids(&1, stack, user))}
  end

  @doc """
  The names of the notes among a system's `items`, beside their heads, in the
  system's coordinates, each drawn when `shown` says. `stack` says where each
  head's staff sits in the system.
  """
  @spec note_names([struct()], StaffStack.t(), :always | :when_selected) :: [ReadingAid.t()]
  def note_names(items, stack, shown) do
    for %Glyph{role: :notehead, staff: staff} = head <- items do
      place = StaffStack.place(stack, staff)
      step = Staff.top_step(place) - round((head.y - Staff.top(place)) * 2)

      %ReadingAid{
        x: head.x + @name_x,
        y: head.y,
        text: name(step, head),
        kind: :note,
        note_id: head.id,
        shown: shown
      }
    end
  end

  @doc """
  The staff letters for one line of music whose staves are `stack`, in its
  system's coordinates.
  """
  @spec staff_letters(StaffStack.t()) :: [ReadingAid.t()]
  def staff_letters(stack) do
    Enum.flat_map(stack, &letters_of/1) ++ Enum.flat_map(stack, &middle_c/1)
  end

  defp aids(%System{items: items}, stack, user) do
    letters(user.letter_staves, stack) ++
      names(user.show_note_names, user.note_names_in_edit_only, items, stack)
  end

  # Steps an even distance from the top line are lines; the others, spaces.
  defp column(0), do: {:line, @line_x}
  defp column(1), do: {:space, @space_x}

  defp letter(step), do: Enum.at(@letters, Integer.mod(step, 7))

  defp letters(true = _letter_staves?, stack), do: staff_letters(stack)
  defp letters(false, _stack), do: []

  # A staff's five lines and four spaces: from its top line down, a line on
  # every other step.
  defp letters_of(place) do
    top = Staff.top_step(place)

    for step <- top..(top - 2 * Staff.height())//-1 do
      {kind, x} = column(rem(top - step, 2))
      %ReadingAid{x: x, y: Staff.y(place, step), text: letter(step), kind: kind}
    end
  end

  # Middle C where the staff writes it on a ledger line (below the treble,
  # above the bass); none where it falls on the staff.
  defp middle_c(place) do
    case Staff.ledger_steps(place, @middle_c) do
      [] ->
        []

      _ledgers ->
        [%ReadingAid{x: @middle_c_x, y: Staff.y(place, @middle_c), text: "C", kind: :middle_c}]
    end
  end

  # Sharp or flat as it sounds; a natural only where the score writes one.
  defp name(step, %Glyph{alter: 0, sign: 0}), do: letter(step) <> "♮"
  defp name(step, %Glyph{alter: alter}) when alter in [nil, 0], do: letter(step)
  defp name(step, %Glyph{alter: alter}), do: letter(step) <> Map.fetch!(@signs, alter)

  defp names(true = _show?, true = _edit_only?, items, stack) do
    note_names(items, stack, :when_selected)
  end

  defp names(true, false, items, stack), do: note_names(items, stack, :always)
  defp names(false, _edit_only?, _items, _stack), do: []

  defp with_aids(%System{items: items} = system, stack, user) do
    %{system | items: items ++ aids(system, stack, user)}
  end
end
