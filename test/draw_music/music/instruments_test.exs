defmodule DrawMusic.Music.InstrumentsTest do
  use ExUnit.Case, async: true

  alias DrawMusic.Music.{InstrumentProfile, Instruments, Part}

  test "every program has a profile inside A0–C8, on a layout a part can have" do
    layouts = Part.layouts() -- [:percussion]

    for program <- 0..127 do
      %InstrumentProfile{} = profile = Instruments.profile(program)

      assert profile.program == program
      assert 21 <= profile.lowest_midi and profile.lowest_midi < profile.highest_midi
      assert profile.highest_midi <= 108
      assert profile.layout in layouts
    end
  end

  test "the usual instruments have their usual range, staff and short name" do
    assert summary(73) == {60, 96, :treble, "Fl."}
    assert summary(41) == {48, 88, :alto, "Vla."}
    assert summary(0) == {21, 108, :grand, "Pno."}
    assert summary(24) == {40, 88, :treble_8vb, "Gtr."}
    # The chanter's nine notes, G4 to A5.
    assert summary(109) == {67, 81, :treble, nil}
  end

  test "a range is named by its lowest and highest notes" do
    assert Instruments.range_name(73) == "C4–C7"
    assert Instruments.range_name(0) == "A0–C8"
  end

  # B♭, E♭ and A♭ as flats; C♯ and F♯ as sharps.
  test "black keys in a range are spelt the way players name them" do
    assert Instruments.range_name(70) == "B♭1–E♭5"
    assert Instruments.range_name(64) == "A♭3–E6"
    assert Instruments.range_name(56) == "F♯3–D6"
    assert Instruments.range_name(65) == "C♯3–A5"
  end

  defp summary(program) do
    profile = Instruments.profile(program)
    {profile.lowest_midi, profile.highest_midi, profile.layout, profile.short_name}
  end
end
