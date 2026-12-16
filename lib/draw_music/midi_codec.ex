defmodule DrawMusic.MidiCodec do
  @moduledoc """
  Converts versions to and from Standard MIDI Files. File encoding and
  decoding is done by `ExMidi.MidiFile`; `DrawMusic.MidiCodec.Writer` maps
  scores to MIDI events and `DrawMusic.MidiCodec.Reader` maps them back.
  This module is their entry point and describes the format.

  Export writes Format 1 at 960 ticks per quarter: a conductor track (name,
  credits, tempo, time and key signature) and one track per part, in score
  order, named after the part, with its GM program and all its notes (both
  staves of a two-staff part). Parts take channels 1, 2, … skipping 10,
  General MIDI's drums; with all sixteen parts, the sixteenth shares
  channel 16 with the fifteenth, so other programs play both on one of
  their two instruments, and the same pitch held in both ends at the first
  note-off. Notes with no part, or a part the score doesn't have, go on
  the first part's track. The conductor track also carries the complete
  version as JSON in a sequencer-specific event (manufacturer id 0x7D,
  reserved for non-commercial use), so files made here re-import exactly.

  Import uses that JSON when present. Otherwise it converts the notes:
  times are rounded to the nearest 64th; each track (each channel of a
  track holding several) becomes a part on its program, with the
  instrument's usual staves, and two neighbouring tracks of a grand-staff
  instrument, the higher first, become one part's two hands
  (`DrawMusic.MidiCodec.TrackParts` has the rules). On a staff, notes
  struck together with the same length become a chord, placed in the
  lowest of the staff's four voices that is free at that moment, so a held
  note under moving ones keeps its length. Overlaps of less than a
  sixteenth are legato playing and are trimmed. A chord that finds all
  four voices busy is dropped. Gaps become rests. Percussion (channel 10)
  is ignored.
  """

  alias DrawMusic.Library.{Import, Version}
  alias DrawMusic.MidiCodec.{Reader, Writer}

  @doc "Encodes a version (with key and composition loaded) as a .mid binary."
  @spec export(Version.t()) :: {:ok, binary()} | {:error, term()}
  defdelegate export(version), to: Writer

  @doc """
  Reads a .mid file into a `DrawMusic.Library.Import` for
  `DrawMusic.Library.import_score/4`. The name comes from the first track
  name, else `filename` without its extension.
  """
  @spec import(Path.t(), String.t()) ::
          {:ok, Import.t()}
          | {:error, :invalid_midi | :smpte_unsupported | :unrepresentable | :before_start}
  defdelegate import(path, filename), to: Reader
end
