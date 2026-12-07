defmodule DrawMusic.Engraving.LayoutTest do
  use ExUnit.Case, async: true

  import DrawMusic.MusicHelpers

  alias DrawMusic.Engraving.{Beam, Layout, MeasureGeometry, Rests, Staff, TempoMark, Tie}
  alias DrawMusic.Music.{Context, Editing, Score}

  @ctx %Context{}

  describe "positions on the staff" do
    test "middle C takes one ledger line on either staff" do
      for staff <- [:treble, :bass] do
        {score, _id} = place("C4", %{staff: staff})
        layout = Layout.layout(score, @ctx)

        assert [%{y1: y}] = role(layout, :ledger)
        assert y == Staff.y(staff, elem(pitch!("C4"), 0))
      end
    end

    test "notes inside the staff need no ledger lines" do
      {score, _id} = place("E4", %{})
      assert role(Layout.layout(score, @ctx), :ledger) == []
    end

    test "the key signature writes its signs on both staves, in order" do
      layout = Layout.layout(Score.new(), %Context{sf: -3})
      key = role(layout, :key)

      assert length(key) == 6
      assert Enum.all?(key, &(&1.glyph == :accidentalFlat))
      # B♭ first: the middle line of the treble staff.
      assert hd(Enum.sort_by(key, &{&1.y > Staff.bottom() / 2, &1.x})).y == Staff.middle(:treble)
    end
  end

  describe "stems and beams" do
    test "stems follow the stem rules, and voices split up and down" do
      {low, _id} = place("C4", %{})
      {high, _id} = place("A5", %{})
      assert [%{dir: :up}] = role(Layout.layout(low, @ctx), :stem)
      assert [%{dir: :down}] = role(Layout.layout(high, @ctx), :stem)

      {two, _id} = place("A5", %{voice: 1})
      {two, _id} = place(two, "C4", %{value: :half, voice: 2})

      assert two |> Layout.layout(@ctx) |> role(:stem) |> Enum.map(& &1.dir) |> Enum.sort() ==
               [:down, :up]
    end

    test "beamed notes get one beam per group and no flags" do
      score =
        Enum.reduce([0, 480, 960, 1440], Score.new(), fn offset, score ->
          elem(place(score, "D5", %{offset: offset, value: :eighth}), 0)
        end)

      layout = Layout.layout(score, @ctx)
      assert length(items(layout, &match?(%Beam{}, &1))) == 2
      assert role(layout, :flag) == []
      assert length(role(layout, :stem)) == 4
    end

    test "a lone eighth gets a flag" do
      {score, _id} = place("D5", %{value: :eighth})
      assert [%{glyph: :flag8thDown}] = role(Layout.layout(score, @ctx), :flag)
    end
  end

  describe "rests and accidentals" do
    test "an empty staff shows a whole-bar rest, which can be selected" do
      {score, _id} = place("C5", %{})
      rests = role(Layout.layout(score, @ctx), :rest)
      assert [%{y: y, id: id}] = Enum.filter(rests, &(&1.glyph == :restWhole))
      assert is_binary(id)
      assert y == Staff.top(:bass) + 1
    end

    test "the gaps around a note show rests on the beats, which can be selected" do
      {score, _id} = place("C5", %{})

      treble_rests =
        score
        |> Layout.layout(@ctx)
        |> role(:rest)
        |> Enum.reject(&(&1.glyph == :restWhole))

      assert [%{glyph: :restQuarter, id: a}, %{glyph: :restHalf, id: b}] =
               Enum.sort_by(treble_rests, & &1.x)

      assert is_binary(a) and is_binary(b)
    end

    test "the geometry names the staves drawn as a bar rest, which sits where it's drawn" do
      [measure] = Layout.layout(Score.new(), @ctx).systems |> hd() |> Map.get(:measures)
      assert kinds(measure.bar_rests) == [:treble, :bass]

      {score, _id} = place("C5", %{})
      layout = Layout.layout(score, @ctx)
      [measure] = layout.systems |> hd() |> Map.get(:measures)
      assert kinds(measure.bar_rests) == [:bass]

      # The bass's whole rest is drawn centred, not at beat 1's column.
      [%{x: rest_x}] = Enum.filter(role(layout, :rest), &(&1.glyph == :restWhole))
      assert rest_x == measure.x + (measure.width - Rests.bar_rest_width()) / 2
      assert rest_x > hd(measure.columns).x + 2
    end

    test "an unfilled gap is drawn as an implied rest" do
      rests = role(Layout.layout(Score.new(), @ctx), :rest)
      assert [%{glyph: :restWhole, id: nil}, %{glyph: :restWhole, id: nil}] = rests
    end

    test "a note tied in from the previous bar shows no accidental, nor do later ones in that bar" do
      {score, a} = place(Score.new(2), "C#4", %{offset: 2880})
      {score, b} = place(score, @ctx, 1, "C#4", %{offset: 0})
      {score, _c} = place(score, @ctx, 1, "C#4", %{offset: 960})
      {:ok, score} = Editing.tie(score, @ctx, a, b)

      assert length(role(Layout.layout(score, @ctx), :accidental)) == 1
    end
  end

  test "a score with no measures is drawn as one empty bar" do
    layout = Layout.layout(%Score{measures: []}, @ctx)
    assert [%{measures: [%{index: 0}]}] = layout.systems
  end

  describe "geometry" do
    test "measures map ticks to x and back, and notes sit at their tick" do
      {score, id} = place(Score.new(2), @ctx, 1, "G4", %{offset: 1440, value: :eighth})
      layout = Layout.layout(score, @ctx)
      geom = Enum.at(hd(layout.systems).measures, 1)

      assert Layout.tick_at(geom, Layout.x_of(geom, 5000)) == 5000
      assert [%{x: x}] = items(layout, &(Map.get(&1, :id) == id))
      assert x == Layout.x_of(geom, 3840 + 1440)
    end

    test "every note and rest has an insertion gap before it, shared by both staves" do
      {score, _id} = place("C5", %{offset: 0, value: :quarter})
      {score, _id} = place(score, @ctx, 0, "C3", %{staff: :bass, offset: 960, value: :quarter})
      [geom] = hd(Layout.layout(score, @ctx).systems).measures

      offsets = Enum.map(geom.columns, & &1.offset)
      assert offsets == [0, 960, 1920]
      assert kinds(Enum.at(geom.columns, 1).staves) == [:bass, :treble]

      for [a, b] <- Enum.chunk_every(geom.columns, 2, 1, :discard) do
        assert b.x - a.x >= geom.gap + 2
      end

      # A click in a gap means the next column's start.
      second = Enum.at(geom.columns, 1)
      assert MeasureGeometry.offset_at(geom, second.x - geom.gap / 2) == 960
      assert MeasureGeometry.offset_at(geom, MeasureGeometry.x_at(geom, 1440)) == 1440
    end

    test "a bar stretches to hold its notes" do
      sixteenths =
        Enum.reduce(0..15, Score.new(), fn i, score ->
          {score, _id} = place(score, @ctx, 0, "C5", %{offset: i * 240, value: :sixteenth})
          score
        end)

      {whole, _id} = place("C5", %{offset: 0, value: :whole})

      width = fn score ->
        hd(hd(Layout.layout(score, @ctx).systems).measures).width
      end

      assert width.(sixteenths) > width.(whole)
    end
  end

  # A 4/4 measure is 35 spaces wide at the default spacing, so at width 80
  # each system holds two measures: 0–1, 2–3, 4–5.
  @page 80

  describe "strip and page layouts" do
    setup do
      {score, a} = place(Score.new(6), @ctx, 1, "G4", %{offset: 1920, value: :half})
      {score, b} = place(score, @ctx, 2, "G4", %{offset: 0, value: :half})
      {:ok, score} = Editing.tie(score, @ctx, a, b)
      %{score: score}
    end

    test "strip is a single system holding every measure", %{score: score} do
      assert [system] = Layout.layout(score, @ctx).systems
      assert Enum.map(system.measures, & &1.index) == Enum.to_list(0..5)
    end

    test "page wraps into systems no wider than the page", %{score: score} do
      layout = Layout.layout(score, @ctx, width: @page)

      assert length(layout.systems) > 1
      assert Enum.all?(layout.systems, &(&1.width <= @page + 1.0e-9))

      assert layout.systems |> Enum.flat_map(& &1.measures) |> Enum.map(& &1.index) ==
               Enum.to_list(0..5)

      ys = Enum.map(layout.systems, & &1.y)
      assert ys == Enum.sort(ys)
    end

    test "only the first system shows the time signature", %{score: score} do
      layout = Layout.layout(score, @ctx, width: @page)
      [first | rest] = layout.systems

      assert Enum.any?(first.items, &(Map.get(&1, :role) == :time))
      refute Enum.any?(rest, fn s -> Enum.any?(s.items, &(Map.get(&1, :role) == :time)) end)

      assert Enum.all?(layout.systems, fn s ->
               Enum.count(s.items, &(Map.get(&1, :role) == :clef)) == 2
             end)
    end

    test "a tie across a system break is drawn as two halves" do
      # Tie from the last bar of the first system into the next one.
      [first | _] = Layout.layout(Score.new(6), @ctx, width: @page).systems
      k = List.last(first.measures).index

      {score, a} = place(Score.new(6), @ctx, k, "G4", %{offset: 1920, value: :half})
      {score, b} = place(score, @ctx, k + 1, "G4", %{offset: 0, value: :half})
      {:ok, score} = Editing.tie(score, @ctx, a, b)

      assert length(items(Layout.layout(score, @ctx), &match?(%Tie{}, &1))) == 1

      layout = Layout.layout(score, @ctx, width: @page)
      system_of = for s <- layout.systems, m <- s.measures, into: %{}, do: {m.index, s.index}
      assert system_of[k] != system_of[k + 1]

      ties = for s <- layout.systems, %Tie{} <- s.items, do: s.index
      assert Enum.sort(ties) == [system_of[k], system_of[k + 1]]
    end
  end

  describe "the opening tempo marking" do
    test "goes over the first beat, with the starting tempo, above the bar buttons" do
      {score, _id} = place("G4", %{})
      ctx = %Context{tempo_bpm: 120}
      layout = Layout.layout(score, ctx, marking: "Allegro")

      assert [%TempoMark{words: "Allegro", bpm: 120, id: nil} = mark] =
               items(layout, &match?(%TempoMark{}, &1))

      assert [%{x: note_x}] = role(layout, :notehead)
      assert_in_delta mark.x, note_x, 1.0
      # Above the editor's bar buttons, centred 2.2 above the top line.
      assert mark.y <= -3.5
      assert mark.width > TempoMark.width(%{mark | words: nil})
    end

    test "isn't drawn without a marking" do
      assert items(Layout.layout(Score.new(), @ctx), &match?(%TempoMark{}, &1)) == []
    end
  end

  defp items(layout, filter) do
    for system <- layout.systems, item <- system.items, filter.(item), do: item
  end

  # The kinds of `staves` (each `{part_id, kind}`), in order.
  defp kinds(staves), do: Enum.map(staves, fn {_part_id, kind} -> kind end)

  defp place(score \\ Score.new(), ctx \\ @ctx, index \\ 0, spn, attrs) do
    note!(score, ctx, index, spn, Map.merge(%{staff: :treble, offset: 0, value: :quarter}, attrs))
  end

  defp role(layout, role), do: items(layout, &(Map.get(&1, :role) == role))
end
