defmodule DrawMusic.Music.VoicingTest do
  use ExUnit.Case, async: true

  alias DrawMusic.Music.{Duration, Pitch, Voicing}

  @q Duration.ppq()
  @sf 0

  test "notes struck together with the same length form one chord" do
    entries = Voicing.entries([{60, 0, @q}, {64, 0, @q}], :treble, @sf, nil)

    assert Enum.map(entries, &{&1.event.voice, &1.start, &1.ticks}) == [{1, 0, @q}, {1, 0, @q}]
  end

  test "a legato overlap under a sixteenth is trimmed" do
    [first, _second] = Voicing.entries([{60, 0, @q + 20}, {62, @q, @q}], :treble, @sf, nil)

    assert first.ticks == @q
  end

  test "a held note under moving ones takes another voice" do
    entries = Voicing.entries([{48, 0, 4 * @q}, {60, 0, @q}, {62, @q, @q}], :treble, @sf, nil)
    voice_of = Map.new(entries, &{&1.event.step, &1.event.voice})

    step = fn midi ->
      midi |> Pitch.spell(@sf) |> elem(0)
    end

    # C3 is held while C4 then D4 move above it.
    refute voice_of[step.(48)] == voice_of[step.(60)]
    assert voice_of[step.(60)] == voice_of[step.(62)]
  end

  test "a chord that finds all four voices busy is dropped" do
    # Four lengths, so four separate chords, one per voice, higher ones
    # first; the lowest, fifth, finds none.
    held = for {key, beats} <- [{48, 5}, {50, 4}, {52, 3}, {53, 2}], do: {key, 0, beats * @q}
    entries = Voicing.entries(held ++ [{43, 0, @q}], :treble, @sf, nil)

    assert length(entries) == 4
    refute Enum.any?(entries, &(&1.ticks == @q))
  end

  test "keys spelled on the same letter keep the first, so a chord never stacks two" do
    # In C major, C4 and C#4 are both spelled on C.
    assert [_one] = Voicing.entries([{60, 0, @q}, {61, 0, @q}], :treble, @sf, nil)
  end

  test "notes carry the part id given" do
    [entry] = Voicing.entries([{60, 0, @q}], :treble, @sf, "part-1")

    assert entry.event.part_id == "part-1"
    assert entry.event.staff == :treble
  end
end
