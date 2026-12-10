defmodule DrawMusicWeb.EditorSupport.ReadingAidsTest do
  use ExUnit.Case, async: true

  import DrawMusic.MusicHelpers

  alias DrawMusic.Accounts.User
  alias DrawMusic.Engraving.{Engraved, Layout, Staff, StaffPlace, StaffStack, System}
  alias DrawMusic.Music.{Context, Part, Score}
  alias DrawMusicWeb.EditorSupport.{ReadingAid, ReadingAids}

  @grand StaffStack.new([{"piano", :treble}, {"piano", :bass}])
  @flute_viola StaffStack.new([{"flute", :treble}, {"viola", :alto}])
  @tenor_8vb StaffStack.new([{"cello", :tenor}, {"guitar", :treble_8vb}])

  test "each staff's lines and spaces are lettered by its clef, top to bottom" do
    assert letters(@grand, 0, :line) == ~w(F D B G E)
    assert letters(@grand, 0, :space) == ~w(E C A F)
    assert letters(@grand, 1, :line) == ~w(A F D B G)
    assert letters(@grand, 1, :space) == ~w(G E C A)

    assert letters(@flute_viola, 0, :line) == ~w(F D B G E)
    assert letters(@flute_viola, 1, :line) == ~w(G E C A F)
    assert letters(@flute_viola, 1, :space) == ~w(F D B G)

    assert letters(@tenor_8vb, 0, :line) == ~w(E C A F D)
    assert letters(@tenor_8vb, 1, :line) == ~w(F D B G E)
  end

  test "middle C is marked below the treble and above the bass" do
    assert [below_treble, above_bass] = middle_cs(@grand)

    assert below_treble.y > 4 and above_bass.y < 12
    assert below_treble.text == "C" and above_bass.text == "C"
  end

  # Alto, tenor and treble 8vb write middle C on the staff, already lettered.
  test "middle C is marked only where it needs a ledger line" do
    assert [below_flute] = middle_cs(@flute_viola)
    assert below_flute.y == 5
    assert [] = middle_cs(@tenor_8vb)
  end

  # In G major: F♯ (the key's), F♮ (written), F♯ again (written), then a C.
  test "every note is named as it sounds, with ♮ only where one is written" do
    ctx = %Context{sf: 1}
    notes = [{"F#4", 0}, {"F4", 960}, {"F#4", 1920}, {"C5", 2880}]

    score =
      Enum.reduce(notes, Score.new(1), fn {spn, offset}, score ->
        {score, _id} =
          note!(score, ctx, 0, spn, %{staff: :treble, offset: offset, value: :quarter})

        score
      end)

    names = score |> names_in(ctx) |> Enum.sort_by(& &1.x)

    assert Enum.map(names, & &1.text) == ~w(F♯ F♮ F♯ C)
    assert Enum.all?(names, &(&1.kind == :note and &1.shown == :when_selected))
    assert names |> Enum.map(& &1.note_id) |> Enum.uniq() |> length() == 4
  end

  # The viola's alto staff sits below the flute's: its middle line is middle C.
  test "notes are named on every part's staff" do
    ctx = %Context{}
    flute = %{Part.grand(73) | name: "Flute", layout: :treble}
    viola = %{Part.grand(41) | name: "Viola", layout: :alto}
    score = %{Score.new(1) | parts: [flute, viola]}

    {score, _id} =
      note!(score, ctx, 0, "F5", %{part_id: flute.id, staff: :treble, offset: 0, value: :half})

    {score, _id} =
      note!(score, ctx, 0, "C4", %{part_id: viola.id, staff: :alto, offset: 0, value: :half})

    names = score |> names_in(ctx) |> Enum.sort_by(& &1.y)

    assert Enum.map(names, & &1.text) == ~w(F C)
  end

  test "added to every line of music only when the user wants them" do
    system = fn index ->
      %System{index: index, width: 10.0, measures: [], items: []}
    end

    engraved = %Engraved{
      width: 10.0,
      height: 30.0,
      systems: [system.(0), system.(1)],
      staff_stack: @flute_viola
    }

    assert ReadingAids.add(engraved, %User{letter_staves: false}) == engraved

    for %System{items: items} <- ReadingAids.add(engraved, %User{letter_staves: true}).systems do
      assert items == ReadingAids.staff_letters(@flute_viola)
    end
  end

  # The letters of one kind on the stack's staff at `index`, top to bottom.
  defp letters(stack, index, kind) do
    %StaffPlace{top: top} = Enum.at(stack, index)

    for %ReadingAid{kind: ^kind, y: y, text: text} <-
          Enum.sort_by(ReadingAids.staff_letters(stack), & &1.y),
        y >= top and y <= top + Staff.height(),
        do: text
  end

  defp middle_cs(stack) do
    for(%ReadingAid{kind: :middle_c} = c <- ReadingAids.staff_letters(stack), do: c)
    |> Enum.sort_by(& &1.y)
  end

  # The names of the notes on the score's one line of music.
  defp names_in(score, ctx) do
    engraved = Layout.layout(score, ctx, width: 60)
    [system] = engraved.systems
    ReadingAids.note_names(system.items, engraved.staff_stack, :when_selected)
  end
end
