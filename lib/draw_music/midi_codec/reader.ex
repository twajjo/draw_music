defmodule DrawMusic.MidiCodec.Reader do
  @moduledoc """
  Reads a Standard MIDI File into a `DrawMusic.Library.Import`, for
  `DrawMusic.MidiCodec.import/2`: from our embedded JSON when present, else
  by converting the notes (the moduledoc of `DrawMusic.MidiCodec` has the
  rules).
  """

  import Bitwise, only: [<<<: 2]

  alias DrawMusic.Library.{Import, Version}
  alias DrawMusic.MidiCodec.Format

  alias DrawMusic.Music.{
    Context,
    Duration,
    Editing,
    KeyDetection,
    Pitch,
    Score,
    TempoChange,
    Timeline,
    Voicing
  }

  alias ExMidi.MidiFile

  @ppq Format.ppq()
  @grid Duration.ticks(:sixty_fourth)
  # A division with the top bit set counts SMPTE frames, not ticks per quarter.
  @smpte_division 0x8000
  @minor_mode_byte Format.mode_byte(:minor)
  @signature Format.signature()
  @credit_fields Format.credit_fields()
  @version_fields Format.version_fields()
  @time_denominators Context.time_denominators()
  @tempo_range Context.tempo_range()
  @defaults %Context{}
  @default_program %Version{}.instrument
  # MIDI's own default when a file sets no tempo.
  @midi_default_bpm 120
  @microseconds_per_minute Format.microseconds_per_minute()
  @percussion_channel Format.percussion_channel()
  # The key is read from this many opening bars (or the whole piece, when
  # they hold too few notes to tell).
  @opening_bars 8
  @min_key_notes 16
  # A file's key signature when nobody set one.
  @unset_key {0, :major}
  # Tempo steps this small (a share of the tempo before), this close
  # together, all the same way, make a rit. or accel.
  @ramp_step 0.15
  @ramp_gap 2 * @ppq

  @doc "See `DrawMusic.MidiCodec.import/2`."
  @spec import(Path.t(), String.t()) ::
          {:ok, Import.t()}
          | {:error, :invalid_midi | :smpte_unsupported | :unrepresentable | :before_start}
  def import(path, filename) do
    case MidiFile.read(path) do
      {:midi_file, _format, division, tracks} when division < @smpte_division ->
        tracks = Enum.map(tracks, &absolute/1)
        name = track_name(tracks) || Path.rootname(Path.basename(filename))

        case embedded_payload(tracks) do
          {:ok, payload} -> {:ok, from_payload(payload, name)}
          :none -> convert(tracks, division, name)
        end

      {:midi_file, _format, _division, _tracks} ->
        {:error, :smpte_unsupported}

      {:error, _reason} ->
        {:error, :invalid_midi}
    end
  end

  defp absolute({:track, events}) do
    {events, _tick} =
      Enum.map_reduce(events, 0, fn {name, delta, values}, tick ->
        {{tick + delta, name, values}, tick + delta}
      end)

    events
  end

  # One list of notes per staff, so a staff's voices are shared out among
  # all the tracks that land on it.
  defp assign_staves(per_track) do
    case Enum.reject(per_track, &(&1 == [])) do
      [treble, bass | others] ->
        [{:treble, more_treble}, {:bass, more_bass}] = split_at_middle_c(Enum.concat(others))
        [{:treble, treble ++ more_treble}, {:bass, bass ++ more_bass}]

      [only] ->
        split_at_middle_c(only)

      [] ->
        []
    end
  end

  defp bpm(microseconds_per_quarter) do
    (@microseconds_per_minute / microseconds_per_quarter)
    |> round()
    |> max(@tempo_range.first)
    |> min(@tempo_range.last)
  end

  defp convert(tracks, division, name) do
    all = Enum.concat(tracks)
    {num, den} = time_signature_of(all)

    staves =
      tracks
      |> Enum.map(&played_notes(&1, division))
      |> assign_staves()

    {sf, mode} = start_key(key_signature(all), staves, %Context{time_num: num, time_den: den})
    {tempo_bpm, tempos} = tempos(all, division)

    ctx = %Context{
      sf: sf,
      mode: mode,
      time_num: num,
      time_den: den,
      tempo_bpm: tempo_bpm
    }

    entries =
      Enum.flat_map(staves, fn {staff, notes} -> Voicing.entries(notes, staff, sf, nil) end)

    with {:ok, score} <- Timeline.rebar(%{Score.new() | tempos: tempos}, ctx, entries) do
      {:ok,
       %Import{
         name: name,
         composition: %{},
         key: %{sf: sf, mode: mode},
         version: %{
           time_num: num,
           time_den: den,
           tempo_bpm: ctx.tempo_bpm,
           instrument: program(all),
           score: Editing.fill_rests(score, ctx)
         }
       }}
    end
  end

  defp decode_payload(json) do
    case JSON.decode(json) do
      {:ok, payload} when is_map(payload) -> {:ok, payload}
      _invalid -> nil
    end
  end

  defp embedded_payload(tracks) do
    Enum.find_value(tracks, :none, fn events ->
      Enum.find_value(events, fn
        {_tick, :sequencer_specific, [@signature <> json]} -> decode_payload(json)
        _event -> nil
      end)
    end)
  end

  defp from_payload(payload, name) do
    %Import{
      name: name,
      composition: known(payload["composition"], @credit_fields),
      key: known(payload["key"], [:sf, :mode]),
      version: known(payload["version"], @version_fields)
    }
  end

  defp group_ramps([]), do: []

  defp group_ramps([first | rest] = changes) do
    case ramp_run(changes) do
      [_one, _two, _three | _more] = run ->
        {last_tick, last_bpm} = List.last(run)
        {tick, bpm} = first

        [
          %TempoChange{
            id: Ecto.UUID.generate(),
            tick: tick,
            bpm: bpm,
            to_tick: last_tick,
            to_bpm: last_bpm
          }
          | group_ramps(Enum.drop(changes, length(run)))
        ]

      _short ->
        {tick, bpm} = first
        [%TempoChange{id: Ecto.UUID.generate(), tick: tick, bpm: bpm} | group_ramps(rest)]
    end
  end

  # The file's key signature, or nil when it sets none.
  defp key_signature(events) do
    Enum.find_value(events, fn
      {_tick, :key_signature, [<<sf::signed-8, mi>>]} when sf in -7..7 ->
        {sf, if(mi == @minor_mode_byte, do: :minor, else: :major)}

      _event ->
        nil
    end)
  end

  # String-keyed map -> atom-keyed map with only the expected fields. A
  # field the file left empty is left out, so its default applies.
  defp known(map, fields) when is_map(map) do
    for field <- fields, map[Atom.to_string(field)] != nil, into: %{} do
      {field, map[Atom.to_string(field)]}
    end
  end

  defp known(_not_a_map, _fields), do: %{}

  # [{midi, start, ticks}] in our ticks, from note on/off pairs.
  defp played_notes(events, division) do
    last_tick =
      events
      |> Enum.map(&elem(&1, 0))
      |> Enum.max(fn -> 0 end)

    {notes, open} =
      Enum.reduce(events, {[], %{}}, fn
        {_t, _name, [@percussion_channel | _]}, acc ->
          acc

        {tick, :on, [channel, key, _vel]}, {notes, open} ->
          {notes, Map.update(open, {channel, key}, [tick], &(&1 ++ [tick]))}

        {tick, :off, [channel, key, _vel]}, {notes, open} ->
          case Map.get(open, {channel, key}, []) do
            [] -> {notes, open}
            [start | rest] -> {[{key, start, tick} | notes], Map.put(open, {channel, key}, rest)}
          end

        _event, acc ->
          acc
      end)

    dangling = for {{_channel, key}, starts} <- open, start <- starts, do: {key, start, last_tick}

    for {key, on, off} <- notes ++ dangling, Pitch.in_range?(key) do
      start = quantize(on, division)
      {key, start, max(quantize(off, division) - start, @grid)}
    end
  end

  defp program(events) do
    Enum.find_value(events, @default_program, fn
      {_tick, :program, [channel, program]} when channel != @percussion_channel -> program
      _event -> nil
    end)
  end

  defp quantize(tick, division), do: round(tick * @ppq / division / @grid) * @grid

  # The longest run from the first change whose steps all go one way.
  defp ramp_run([first | rest]) do
    {run, _direction} =
      Enum.reduce_while(rest, {[first], nil}, fn {tick, bpm} = change,
                                                 {[{last_tick, last_bpm} | _] = run, direction} ->
        step = bpm - last_bpm
        way = if step > 0, do: :up, else: :down

        if direction in [way, nil] and abs(step) <= last_bpm * @ramp_step and
             tick - last_tick <= @ramp_gap do
          {:cont, {[change | run], way}}
        else
          {:halt, {run, direction}}
        end
      end)

    Enum.reverse(run)
  end

  defp split_at_middle_c(notes) do
    {treble, bass} =
      Enum.split_with(notes, fn {key, _start, _ticks} -> key >= Pitch.middle_c() end)

    [{:treble, treble}, {:bass, bass}]
  end

  # The key the music starts in, from its opening bars. The file's own key
  # often isn't set (C major is the usual leftover), so the notes decide;
  # where the file names another key with the same signature, its major or
  # minor is kept (the notes alone can mistake a key for its relative).
  defp start_key(file_key, staves, ctx) do
    opening_end = @opening_bars * Context.measure_ticks(ctx)
    notes = for {_staff, notes} <- staves, {key, start, ticks} <- notes, do: {key, start, ticks}
    opening = Enum.filter(notes, fn {_key, start, _ticks} -> start < opening_end end)
    sample = if length(opening) < @min_key_notes, do: notes, else: opening
    detected = KeyDetection.detect(Enum.map(sample, fn {key, _start, ticks} -> {key, ticks} end))

    case {file_key, detected} do
      {file_key, nil} -> file_key || {@defaults.sf, @defaults.mode}
      {{sf, _mode} = file_key, {sf, _detected_mode}} when file_key != @unset_key -> file_key
      {_file_key, detected} -> detected
    end
  end

  # The starting tempo and the changes after it. A change to the tempo
  # already in force is dropped. A run of small steps the same way (each at
  # most @ramp_step of the last, at most @ramp_gap apart) is a rit. or
  # accel. from the run's first tempo to its last; any other change is a
  # mark.
  defp tempos(events, division) do
    changes =
      events
      |> Enum.flat_map(fn
        {tick, :tempo, [mpq]} when mpq > 0 -> [{quantize(tick, division), bpm(mpq)}]
        _event -> []
      end)
      |> Enum.sort_by(&elem(&1, 0))
      # Several at one tick: the last one counts.
      |> Enum.reverse()
      |> Enum.uniq_by(&elem(&1, 0))
      |> Enum.reverse()

    {start, later} =
      case changes do
        [{0, bpm} | later] -> {bpm, later}
        later -> {@midi_default_bpm, later}
      end

    {kept, _bpm} =
      Enum.flat_map_reduce(later, start, fn
        {_tick, bpm}, bpm -> {[], bpm}
        {_tick, bpm} = change, _previous -> {[change], bpm}
      end)

    {start, group_ramps(kept)}
  end

  defp text(bytes) do
    trimmed =
      bytes
      |> IO.iodata_to_binary()
      |> String.trim()

    case trimmed do
      "" -> nil
      text -> text
    end
  end

  defp time_signature_of(events) do
    Enum.find_value(events, {@defaults.time_num, @defaults.time_den}, fn
      {_tick, :time_signature, [<<num, dd, _rest::binary>>]} ->
        den = 1 <<< dd
        if num in 1..Context.max_time_num() and den in @time_denominators, do: {num, den}

      _event ->
        nil
    end)
  end

  defp track_name(tracks) do
    Enum.find_value(tracks, fn events ->
      Enum.find_value(events, fn
        {_tick, :seq_name, bytes} -> text(bytes)
        _event -> nil
      end)
    end)
  end
end
