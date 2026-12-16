defmodule DrawMusic.MidiCodecTest do
  use ExUnit.Case, async: true

  import DrawMusic.MusicHelpers

  alias DrawMusic.Library.{Composition, Key, Version}
  alias DrawMusic.MidiCodec
  alias DrawMusic.Music.{Context, Editing, Note, Part, Pitch, Score, TempoChange}
  alias ExMidi.MidiFile

  @moduletag :tmp_dir

  test "a file exported here re-imports exactly", %{tmp_dir: dir} do
    ctx = %Context{sf: 1, time_num: 3, time_den: 4}
    {score, a} = note!(Score.new(2), ctx, 0, "F#4", %{staff: :treble, offset: 960, value: :half})
    {score, b} = note!(score, ctx, 1, "F#4", %{staff: :treble, offset: 0, value: :quarter})
    {score, _id} = note!(score, ctx, 0, "G2", %{staff: :bass, offset: 0, value: :half, dots: 1})
    {:ok, score} = Editing.tie(score, ctx, a, b)

    composition = %Composition{name: "Waltz", composer: "J. Doe"}
    key = %Key{sf: 1, mode: :major, composition: composition}
    version = %Version{number: 1, key: key, time_num: 3, time_den: 4, tempo_bpm: 90, score: score}

    {:ok, binary} = MidiCodec.export(version)
    {:ok, imported} = import_binary(binary, dir)

    assert imported.name == "Waltz"
    assert imported.composition.composer == "J. Doe"
    assert imported.key.sf == 1
    assert %{time_num: 3, time_den: 4, tempo_bpm: 90} = imported.version

    round_tripped = score_of(imported.version)
    assert notes(round_tripped) == notes(score)
    assert tie_chain(round_tripped, a) == [a, b]
  end

  # Other programs read the tempo events, not our JSON: the start, each
  # mark, and a rit. as a step on each beat ending on its last tempo.
  test "tempo changes are written as tempo events", %{tmp_dir: dir} do
    tempos = [
      %TempoChange{tick: 960, bpm: 60},
      %TempoChange{tick: 1920, bpm: 60, to_tick: 3840, to_bpm: 40}
    ]

    composition = %Composition{name: "Slowing"}
    key = %Key{sf: -1, mode: :minor, composition: composition}
    score = %{Score.new() | tempos: tempos}
    version = %Version{number: 1, key: key, time_num: 4, time_den: 4, tempo_bpm: 90, score: score}

    {:ok, binary} = MidiCodec.export(version)
    path = Path.join(dir, "out.mid")
    File.write!(path, binary)
    {:midi_file, 1, 960, [{:track, conductor} | _staves]} = MidiFile.read(path)

    {tempo_events, _tick} =
      Enum.flat_map_reduce(conductor, 0, fn {name, delta, values}, tick ->
        tick = tick + delta

        case {name, values} do
          {:tempo, [mpq]} -> {[{tick, round(60_000_000 / mpq)}], tick}
          _other -> {[], tick}
        end
      end)

    assert tempo_events == [{0, 90}, {960, 60}, {1920, 60}, {2880, 50}, {3840, 40}]
    assert Enum.any?(conductor, &match?({:key_signature, 0, [<<-1::signed-8, 1>>]}, &1))
  end

  describe "export by part" do
    test "each part is its own named track, on its own channel and instrument", %{tmp_dir: dir} do
      flute = Part.new(73)
      piano = Part.grand(0)
      score = %{Score.new(1) | parts: [flute, piano]}
      {score, _id} = note!(score, %Context{}, 0, "C5", on(flute, :treble))
      {score, _id} = note!(score, %Context{}, 0, "E4", on(piano, :treble))
      {score, _id} = note!(score, %Context{}, 0, "C3", on(piano, :bass))

      assert parts_of(score, dir) == [
               {"Flute", [{0, 73}], [{0, 72}]},
               {"Acoustic Grand Piano", [{1, 0}], [{1, 48}, {1, 64}]}
             ]
    end

    test "channel 10 is left for drums", %{tmp_dir: dir} do
      channels = channels_of(score_with_parts(10), dir)
      assert channels == Enum.to_list(0..8) ++ [10]
    end

    test "a sixteenth part shares the last channel", %{tmp_dir: dir} do
      channels = channels_of(score_with_parts(16), dir)
      assert channels == Enum.to_list(0..8) ++ Enum.to_list(10..15) ++ [15]
    end

    test "notes with no part, or an unknown one, go on the first part's track", %{tmp_dir: dir} do
      parts = for _n <- 1..2, do: Part.new(73)
      score = %{Score.new(1) | parts: parts}
      [measure] = score.measures
      no_part = loose_note(35, nil)
      unknown = loose_note(37, Ecto.UUID.generate())
      score = %{score | measures: [%{measure | notes: [no_part, unknown]}]}

      assert [{_name, [{0, 73}], [{0, 72}, {0, 76}]}, {_other, [{1, 73}], []}] =
               parts_of(score, dir)
    end

    test "a score with no parts writes one track", %{tmp_dir: dir} do
      score = %{Score.new(1) | parts: []}
      [measure] = score.measures
      score = %{score | measures: [%{measure | notes: [loose_note(35, nil)]}]}
      assert [{"Acoustic Grand Piano", [{0, 0}], [{0, 72}]}] = parts_of(score, dir)
    end
  end

  describe "plain MIDI files" do
    # 480 ticks per quarter. Treble: C5 then D5, played legato (overlapping
    # by 20 ticks). Bass: C3 held for a half note under eighths E3, G3.
    defp plain_file do
      treble = [
        {:on, 0, [0, 72, 80]},
        {:on, 240, [0, 74, 80]},
        {:off, 20, [0, 72, 0]},
        {:off, 220, [0, 74, 0]},
        {:track_end, 0, []}
      ]

      bass = [
        {:on, 0, [1, 48, 80]},
        {:on, 0, [1, 52, 80]},
        {:off, 240, [1, 52, 0]},
        {:on, 0, [1, 55, 80]},
        {:off, 240, [1, 55, 0]},
        {:off, 480, [1, 48, 0]},
        {:track_end, 0, []}
      ]

      {:midi_file, 1, 480, [{:track, treble}, {:track, bass}]}
    end

    test "held notes keep their length in another voice; legato overlaps are trimmed", %{
      tmp_dir: dir
    } do
      path = Path.join(dir, "Plain Song.mid")
      :ok = MidiFile.write(plain_file(), path)
      {:ok, imported} = MidiCodec.import(path, "Plain Song.mid")

      assert imported.name == "Plain Song"

      placed =
        for m <- imported.version.score.measures, n <- m.notes do
          {n.staff, n.voice, n.offset, Pitch.name(n.step, n.alter), n.value}
        end

      assert Enum.sort(placed) == [
               {:bass, 1, 0, "E3", :eighth},
               {:bass, 1, 480, "G3", :eighth},
               {:bass, 2, 0, "C3", :half},
               {:treble, 1, 0, "C5", :eighth},
               {:treble, 1, 480, "D5", :eighth}
             ]
    end

    # An organ's hands merge into one grand part; its pedal track, after
    # them, is a part of its own.
    test "a track after two hands is a part of its own", %{tmp_dir: dir} do
      treble = [{:on, 0, [0, 72, 80]}, {:off, 480, [0, 72, 0]}, {:track_end, 0, []}]
      bass = [{:on, 0, [1, 52, 80]}, {:off, 960, [1, 52, 0]}, {:track_end, 0, []}]
      pedal = [{:on, 0, [2, 43, 80]}, {:off, 480, [2, 43, 0]}, {:track_end, 0, []}]

      path = Path.join(dir, "Organ.mid")

      :ok =
        MidiFile.write(
          {:midi_file, 1, 480, [{:track, treble}, {:track, bass}, {:track, pedal}]},
          path
        )

      {:ok, imported} = MidiCodec.import(path, "Organ.mid")
      %Score{parts: [hands, pedals]} = score = imported.version.score

      placed =
        for m <- score.measures, n <- m.notes do
          {n.part_id, n.staff, Pitch.name(n.step, n.alter)}
        end

      assert Enum.sort(placed) ==
               Enum.sort([
                 {hands.id, :treble, "C5"},
                 {hands.id, :bass, "E3"},
                 {pedals.id, :bass, "G2"}
               ])

      ctx = %Context{time_num: imported.version.time_num, time_den: imported.version.time_den}
      assert {:ok, _score} = Editing.rebar_to(score, ctx, ctx)
    end

    test "a plain file imports a part per track", %{tmp_dir: dir} do
      flute = [
        {:program, 0, [0, 73]},
        {:on, 0, [0, 77, 80]},
        {:off, 480, [0, 77, 0]},
        {:track_end, 0, []}
      ]

      piano = [
        {:program, 0, [1, 0]},
        {:on, 0, [1, 64, 80]},
        {:on, 0, [1, 48, 80]},
        {:off, 480, [1, 64, 0]},
        {:off, 0, [1, 48, 0]},
        {:track_end, 0, []}
      ]

      path = Path.join(dir, "Duet.mid")
      :ok = MidiFile.write({:midi_file, 1, 480, [{:track, flute}, {:track, piano}]}, path)
      {:ok, imported} = MidiCodec.import(path, "Duet.mid")

      %Score{parts: [flute_part, piano_part]} = score = imported.version.score

      assert {flute_part.name, flute_part.layout, piano_part.name, piano_part.layout} ==
               {"Flute", :treble, "Acoustic Grand Piano", :grand}

      placed =
        for m <- score.measures,
            n <- m.notes,
            do: {n.part_id, n.staff, Pitch.name(n.step, n.alter)}

      assert Enum.sort(placed) ==
               Enum.sort([
                 {flute_part.id, :treble, "F5"},
                 {piano_part.id, :treble, "E4"},
                 {piano_part.id, :bass, "C3"}
               ])
    end

    # A D minor scale with its raised seventh, two octaves up and down.
    defp d_minor_track(key_signature) do
      keys = [62, 64, 65, 67, 69, 70, 73, 74, 73, 70, 69, 67, 65, 64, 62, 62, 57, 62, 65, 69]

      notes =
        Enum.flat_map(keys, fn key -> [{:on, 0, [0, key, 80]}, {:off, 480, [0, key, 0]}] end)

      key_event = if key_signature, do: [{:key_signature, 0, [key_signature]}], else: []
      key_event ++ notes ++ [{:track_end, 0, []}]
    end

    defp import_track(dir, events) do
      path = Path.join(dir, "Key.mid")
      :ok = MidiFile.write({:midi_file, 1, 480, [{:track, events}]}, path)
      {:ok, imported} = MidiCodec.import(path, "Key.mid")
      imported
    end

    test "the key comes from the notes when the file says C major or nothing", %{tmp_dir: dir} do
      assert import_track(dir, d_minor_track(<<0, 0>>)).key == %{sf: -1, mode: :minor}
      assert import_track(dir, d_minor_track(nil)).key == %{sf: -1, mode: :minor}
    end

    test "a file's own key with the notes' signature keeps its major or minor", %{tmp_dir: dir} do
      # F major shares D minor's one flat: the author's word stands.
      assert import_track(dir, d_minor_track(<<-1::signed-8, 0>>)).key == %{sf: -1, mode: :major}
      # E minor doesn't fit the notes: they win.
      assert import_track(dir, d_minor_track(<<1, 1>>)).key == %{sf: -1, mode: :minor}
    end

    # 480 ticks a quarter in the file, 960 here. 100 BPM to start, a mark to
    # 60 on beat 2 (given twice), then three beats on a steady slowing, one
    # step a beat.
    test "tempo changes become marks, and runs of small steps a rit.", %{tmp_dir: dir} do
      mpq = &round(60_000_000 / &1)

      events =
        [
          {:tempo, 0, [mpq.(100)]},
          {:tempo, 480, [mpq.(60)]},
          {:tempo, 0, [mpq.(60)]},
          {:tempo, 1440, [mpq.(58)]},
          {:tempo, 480, [mpq.(55)]},
          {:tempo, 480, [mpq.(52)]},
          {:tempo, 480, [mpq.(50)]}
        ] ++ d_minor_track(nil)

      imported = import_track(dir, events)

      assert imported.version.tempo_bpm == 100

      assert [
               %TempoChange{tick: 960, bpm: 60, to_tick: nil},
               %TempoChange{tick: 3840, bpm: 58, to_tick: 6720, to_bpm: 50}
             ] = imported.version.score.tempos

      assert Enum.all?(imported.version.score.tempos, &is_binary(&1.id))
    end

    test "unreadable files are rejected", %{tmp_dir: dir} do
      assert import_binary("not a midi file", dir) == {:error, :invalid_midi}
    end
  end

  # The channel of each part's track, in order.
  defp channels_of(score, dir) do
    for {_name, [{channel, _program}], _notes} <- parts_of(score, dir), do: channel
  end

  # The tracks after the conductor, as `{name, [{channel, program}],
  # [{channel, midi}]}`, the notes sorted.
  defp parts_of(score, dir) do
    composition = %Composition{name: "Parts"}
    key = %Key{sf: 0, mode: :major, composition: composition}

    version = %Version{
      number: 1,
      key: key,
      time_num: 4,
      time_den: 4,
      tempo_bpm: 120,
      score: score
    }

    {:ok, binary} = MidiCodec.export(version)
    path = Path.join(dir, "parts.mid")
    File.write!(path, binary)
    {:midi_file, 1, 960, [_conductor | tracks]} = MidiFile.read(path)

    for {:track, events} <- tracks do
      name =
        Enum.find_value(events, fn {kind, _delta, value} ->
          kind == :seq_name && to_string(value)
        end)

      programs = for {:program, _delta, [channel, program]} <- events, do: {channel, program}
      notes = for {:on, _delta, [channel, midi, _velocity]} <- events, do: {channel, midi}
      {name, programs, Enum.sort(notes)}
    end
  end

  # A quarter note at the bar's start on the treble staff, at `step`, in
  # the part with `part_id`, placed directly (no part checks).
  defp loose_note(step, part_id) do
    %Note{
      id: Ecto.UUID.generate(),
      staff: :treble,
      offset: 0,
      value: :quarter,
      step: step,
      part_id: part_id
    }
  end

  # A note on `part`'s `staff`, at the bar's start.
  defp on(part, staff), do: %{staff: staff, offset: 0, value: :quarter, part_id: part.id}

  # A score with `count` flute parts, one note each, a step apart (all in
  # the flute's range).
  defp score_with_parts(count) do
    parts = for _n <- 1..count, do: Part.new(73)
    pitches = ~w(C4 D4 E4 F4 G4 A4 B4 C5 D5 E5 F5 G5 A5 B5 C6 D6)

    parts
    |> Enum.zip(pitches)
    |> Enum.reduce(%{Score.new(1) | parts: parts}, fn {part, spn}, score ->
      {score, _id} = note!(score, %Context{}, 0, spn, on(part, :treble))
      score
    end)
  end

  defp import_binary(binary, dir, filename \\ "song.mid") do
    path = Path.join(dir, filename)
    File.write!(path, binary)
    MidiCodec.import(path, filename)
  end

  defp score_of(version_attrs) do
    %Version{number: 1}
    |> Version.changeset(version_attrs)
    |> Ecto.Changeset.apply_action!(:insert)
    |> Map.fetch!(:score)
  end
end
