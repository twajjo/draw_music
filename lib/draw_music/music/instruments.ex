defmodule DrawMusic.Music.Instruments do
  @moduledoc """
  The catalog of instruments a part can be for: one
  `DrawMusic.Music.InstrumentProfile` per General MIDI program (names and
  families are `DrawMusic.Samples`').

  Ranges are the usual orchestration ranges, as the instrument sounds:
  every part is written in concert pitch (`plans/parts-arrangements.md`).
  Instruments without a real range (synths, sound effects) keep the
  piano's, A0–C8.
  """

  alias DrawMusic.Music.{InstrumentProfile, Pitch}

  # The pitch classes of C♯ and F♯, the black keys named as sharps.
  @sharp_classes [1, 6]

  # {programs, lowest MIDI, highest MIDI, layout, short name}, by program.
  # Programs not listed get the piano's range on a grand staff, no short name.
  @table [
    {0..3, 21, 108, :grand, "Pno."},
    {4..5, 21, 108, :grand, "E.Pno."},
    {6..6, 29, 89, :grand, "Hpsd."},
    {7..7, 29, 88, :grand, "Clav."},
    {8..8, 60, 108, :grand, "Cel."},
    {9..9, 79, 108, :treble, "Glock."},
    {10..10, 60, 108, :treble, nil},
    {11..11, 53, 89, :treble, "Vib."},
    {12..12, 36, 96, :grand, "Mar."},
    {13..13, 65, 108, :treble, "Xyl."},
    {14..14, 60, 77, :treble, "T.B."},
    {15..15, 48, 96, :treble, nil},
    {16..20, 24, 96, :grand, "Org."},
    {21..21, 41, 93, :grand, "Acc."},
    {22..22, 60, 96, :treble, "Hca."},
    {23..23, 41, 93, :grand, "Acc."},
    {24..31, 40, 88, :treble_8vb, "Gtr."},
    {32..39, 28, 67, :bass, "B."},
    {40..40, 55, 105, :treble, "Vln."},
    {41..41, 48, 88, :alto, "Vla."},
    {42..42, 36, 81, :bass, "Vc."},
    {43..43, 28, 67, :bass, "Cb."},
    {44..44, 28, 105, :grand, "Str."},
    {45..45, 28, 96, :grand, "Str."},
    {46..46, 24, 103, :grand, "Hp."},
    {47..47, 38, 60, :bass, "Timp."},
    {48..51, 28, 105, :grand, "Str."},
    {52..54, 40, 81, :grand, "Ch."},
    {56..56, 54, 86, :treble, "Tpt."},
    {57..57, 40, 77, :bass, "Tbn."},
    {58..58, 26, 65, :bass, "Tba."},
    {59..59, 54, 86, :treble, "Tpt."},
    {60..60, 35, 77, :treble, "Hn."},
    {61..61, 34, 84, :grand, "Br."},
    {64..64, 56, 88, :treble, "S.Sx."},
    {65..65, 49, 81, :treble, "A.Sx."},
    {66..66, 44, 76, :treble_8vb, "T.Sx."},
    {67..67, 37, 69, :bass, "Bar.Sx."},
    {68..68, 58, 93, :treble, "Ob."},
    {69..69, 52, 84, :treble, "E.H."},
    {70..70, 34, 75, :bass, "Bsn."},
    {71..71, 50, 94, :treble, "Cl."},
    {72..72, 74, 108, :treble, "Picc."},
    {73..73, 60, 96, :treble, "Fl."},
    {74..74, 72, 98, :treble, "Rec."},
    {75..75, 60, 96, :treble, nil},
    {76..76, 60, 84, :treble, nil},
    {77..77, 55, 84, :treble, nil},
    {78..78, 72, 96, :treble, nil},
    {79..79, 60, 84, :treble, nil},
    {104..104, 48, 77, :treble, nil},
    {105..105, 48, 86, :treble, "Bjo."},
    {106..106, 50, 79, :treble, nil},
    {107..107, 55, 91, :treble, nil},
    {108..108, 60, 96, :treble, nil},
    {109..109, 67, 81, :treble, nil},
    {110..110, 55, 105, :treble, "Fdl."},
    {111..111, 60, 84, :treble, nil},
    {112..112, 72, 108, :treble, nil},
    {114..114, 52, 88, :treble, nil}
  ]

  @listed (for {programs, lowest, highest, layout, short_name} <- @table,
               program <- programs,
               into: %{} do
             {program,
              %InstrumentProfile{
                program: program,
                lowest_midi: lowest,
                highest_midi: highest,
                layout: layout,
                short_name: short_name
              }}
           end)

  @profiles (for program <- 0..127, into: %{} do
               {program,
                Map.get(@listed, program, %InstrumentProfile{
                  program: program,
                  lowest_midi: 21,
                  highest_midi: 108,
                  layout: :grand,
                  short_name: nil
                })}
             end)

  @doc "The profile of General MIDI `program`."
  @spec profile(0..127) :: InstrumentProfile.t()
  def profile(program) when program in 0..127, do: Map.fetch!(@profiles, program)

  @doc """
  The range of `program` by its lowest and highest notes, e.g. "C4–C7", its
  black keys spelt as players name them: C♯, E♭, F♯, A♭, B♭.
  """
  @spec range_name(0..127) :: String.t()
  def range_name(program) do
    %InstrumentProfile{lowest_midi: lowest, highest_midi: highest} = profile(program)
    note_name(lowest) <> "–" <> note_name(highest)
  end

  defp note_name(midi) do
    {step, alter} =
      Pitch.spell(midi, spelling_key(Integer.mod(midi, Pitch.semitones_per_octave())))

    Pitch.name(step, alter)
  end

  # C♯ and F♯ as no key spells them (sharps); every other note as E♭ major
  # does (B♭, E♭, A♭, and the naturals).
  defp spelling_key(pitch_class) when pitch_class in @sharp_classes, do: 0
  defp spelling_key(_pitch_class), do: -3
end
