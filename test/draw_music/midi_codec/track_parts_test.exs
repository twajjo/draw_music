defmodule DrawMusic.MidiCodec.TrackPartsTest do
  use ExUnit.Case, async: true

  alias DrawMusic.MidiCodec.TrackParts
  alias DrawMusic.Music.Part

  # Tracks as the reader gives them: absolute `{tick, name, values}` events,
  # at 480 ticks a quarter.
  @division 480

  test "a part per track" do
    flute = track([program(0, 73) | notes(0, [72, 74])])
    piano = track([program(0, 0) | notes(0, [64, 48])])

    assert [
             {%{name: "Flute", instrument: 73, layout: :treble}, [treble: [72, 74]]},
             {%{name: "Acoustic Grand Piano", instrument: 0, layout: :grand},
              [treble: [64], bass: [48]]}
           ] = summary(TrackParts.parts([flute, piano], @division, nil))
  end

  test "track names become part names, but not the piece's name" do
    solo = track([name("Solo"), program(0, 73) | notes(0, [72])])
    titled = track([name("Waltz"), program(1, 42) | notes(1, [48])])

    assert [{%{name: "Solo"}, _solo}, {%{name: "Cello"}, _cello}] =
             summary(TrackParts.parts([solo, titled], @division, "Waltz"))
  end

  test "a track holding several channels splits by channel" do
    format_0 = track([program(0, 73), program(1, 42)] ++ notes(0, [72]) ++ notes(1, [48]))

    assert [
             {%{name: "Flute", layout: :treble}, [treble: [72]]},
             {%{name: "Cello", layout: :bass}, [bass: [48]]}
           ] = summary(TrackParts.parts([format_0], @division, nil))
  end

  describe "two hands" do
    test "a higher and a lower track of a grand-staff instrument make one part" do
      right = track([name("Treble"), program(0, 0) | notes(0, [72, 76])])
      left = track([name("Bass"), program(1, 0) | notes(1, [48, 55])])

      assert [
               {%{name: "Acoustic Grand Piano", layout: :grand},
                [treble: [72, 76], bass: [48, 55]]}
             ] = summary(TrackParts.parts([right, left], @division, nil))
    end

    test "the lower track first stays two parts" do
      left = track([program(0, 0) | notes(0, [48])])
      right = track([program(1, 0) | notes(1, [72])])

      assert [_left, _right] = TrackParts.parts([left, right], @division, nil)
    end

    test "two flutes stay two parts" do
      first = track([program(0, 73) | notes(0, [76])])
      second = track([program(1, 73) | notes(1, [72])])

      assert [{%{layout: :treble}, _first}, {%{layout: :treble}, _second}] =
               summary(TrackParts.parts([first, second], @division, nil))
    end
  end

  test "drums and tracks without notes make no part" do
    drums = track(notes(9, [36, 38]))
    conductor = track([name("Waltz"), {0, :tempo, [500_000]}])

    assert TrackParts.parts([conductor, drums], @division, "Waltz") == []
  end

  # The sixteenth is a pianist whose right hand dips below middle C and
  # whose left reaches above it: the hands keep their staves, and a cello
  # past the sixteenth joins them, on bass.
  test "past sixteen, a piano holds the sixteenth and the rest" do
    flutes = for midi <- 60..74, do: track([program(0, 73) | notes(0, [midi])])
    right = track([program(0, 0) | notes(0, [67, 58])])
    left = track([program(1, 0) | notes(1, [62])])
    cello = track([program(2, 42) | notes(2, [40])])

    parts = summary(TrackParts.parts(flutes ++ [right, left, cello], @division, nil))

    assert length(parts) == 16
    assert {%{name: "Acoustic Grand Piano", layout: :grand}, staves} = List.last(parts)
    assert Enum.sort(staves[:treble]) == [58, 67]
    assert Enum.sort(staves[:bass]) == [40, 62]
  end

  test "past sixteen, a flute's notes move to the piano too" do
    tracks = for midi <- 60..75, do: track([program(0, 73) | notes(0, [midi])])
    cello = track([program(1, 42) | notes(1, [40])])

    assert {%{layout: :grand}, [treble: [75], bass: [40]]} =
             List.last(summary(TrackParts.parts(tracks ++ [cello], @division, nil)))
  end

  test "a choir's voices stay parts of their own" do
    soprano = track([name("Soprano"), program(0, 52) | notes(0, [72])])
    alto = track([name("Alto"), program(1, 52) | notes(1, [67])])

    assert [{%{name: "Soprano"}, _soprano}, {%{name: "Alto"}, _alto}] =
             summary(TrackParts.parts([soprano, alto], @division, nil))
  end

  test "a name is cut to a part name's length, and Latin-1 bytes read as such" do
    long = track([name(String.duplicate("x", 80)), program(0, 73) | notes(0, [72])])
    latin = track([name(<<"Fl", 0xF6, "te">>), program(1, 42) | notes(1, [48])])

    assert [{%{name: cut}, _long}, {%{name: "Flöte"}, _latin}] =
             summary(TrackParts.parts([long, latin], @division, nil))

    assert String.length(cut) == Part.max_name_length()
  end

  test "notes are in our ticks, rounded to the 64th" do
    events = [{0, :on, [0, 72, 80]}, {481, :off, [0, 72, 0]}]

    # No program: a piano, on a grand staff.
    assert [{_part, [treble: [{72, 0, 960}], bass: []]}] =
             TrackParts.parts([track(events)], @division, nil)
  end

  # The notes' pitches in time order.
  defp midis(notes) do
    notes
    |> Enum.sort_by(fn {_midi, start, _ticks} -> start end)
    |> Enum.map(fn {midi, _start, _ticks} -> midi end)
  end

  defp name(text), do: {0, :seq_name, text}

  # One note after another on `channel`, a quarter each.
  defp notes(channel, midis) do
    midis
    |> Enum.with_index()
    |> Enum.flat_map(fn {midi, index} ->
      start = index * @division
      [{start, :on, [channel, midi, 80]}, {start + @division, :off, [channel, midi, 0]}]
    end)
  end

  defp program(channel, program), do: {0, :program, [channel, program]}

  # The parts as `{part, [{staff, [midi]}]}`.
  defp summary(parts) do
    for {part, staves} <- parts do
      {part, for({staff, notes} <- staves, do: {staff, midis(notes)})}
    end
  end

  defp track(events), do: Enum.sort_by(events, &elem(&1, 0))
end
