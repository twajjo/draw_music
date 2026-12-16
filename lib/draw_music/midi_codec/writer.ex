defmodule DrawMusic.MidiCodec.Writer do
  @moduledoc """
  Writes a version as a Standard MIDI File, for
  `DrawMusic.MidiCodec.export/1`, whose moduledoc describes the layout.
  """

  alias DrawMusic.Library.{Composition, Import, Key, Version}
  alias DrawMusic.MidiCodec.Format
  alias DrawMusic.Music.{Context, Part, Playback, Score, Sound, TempoChange}
  alias DrawMusic.Samples
  alias ExMidi.MidiFile

  @ppq Format.ppq()
  @multitrack_format 1
  @signature Format.signature()
  @credit_fields Format.credit_fields()
  @version_fields Format.version_fields()
  @microseconds_per_minute Format.microseconds_per_minute()
  @midi_clocks_per_quarter 24
  @thirty_seconds_per_quarter 8
  @note_on_velocity 80
  @note_off_velocity 64
  # Order of events at the same tick: meta events, then note-offs, then note-ons.
  @meta_rank 0
  @off_rank 1
  @on_rank 2
  @percussion_channel Format.percussion_channel()
  # MIDI's channels, 0-based: sixteen, one of them the drums'.
  @last_channel 15

  @doc "See `DrawMusic.MidiCodec.export/1`."
  @spec export(Version.t()) :: {:ok, binary()} | {:error, term()}
  def export(%Version{key: %Key{composition: %Composition{} = composition}} = version) do
    score = version.score || Score.new()
    ctx = Context.from_version(version)
    sounds = Playback.sounds(score, ctx)

    tracks = [conductor_track(composition, version) | part_tracks(score, sounds)]

    write({:midi_file, @multitrack_format, @ppq, tracks})
  end

  defp conductor_track(composition, version) do
    credits =
      for {field, label} <- [
            subtitle: "Subtitle",
            composer: "Composer",
            arranger: "Arranger",
            lyricist: "Lyricist"
          ],
          value = Map.fetch!(composition, field),
          value not in [nil, ""] do
        {0, @meta_rank, {:text, "#{label}: #{value}"}}
      end

    copyright =
      if composition.copyright in [nil, ""] do
        []
      else
        [{0, @meta_rank, {:copyright, composition.copyright}}]
      end

    track(
      [{0, @meta_rank, {:seq_name, composition.name}}] ++
        copyright ++
        credits ++
        tempo_events(version) ++
        [
          {0, @meta_rank,
           {:time_signature, [time_signature(version.time_num, version.time_den)]}},
          {0, @meta_rank,
           {:key_signature, [<<version.key.sf::signed-8, Format.mode_byte(version.key.mode)>>]}},
          {0, @meta_rank,
           {:sequencer_specific, [@signature <> JSON.encode!(payload(composition, version))]}}
        ]
    )
  end

  defp log2(1), do: 0
  defp log2(n), do: 1 + log2(div(n, 2))

  # Each part's channel, in score order: 0, 1, … skipping the drums', and
  # the last shared once all are taken.
  defp part_channels(count) do
    channels = Enum.reject(0..@last_channel, &(&1 == @percussion_channel))
    for index <- 0..(count - 1)//1, do: Enum.at(channels, index, @last_channel)
  end

  # One part's track: its name, its program, its notes.
  defp part_track(name, channel, program, sounds) do
    notes =
      Enum.flat_map(sounds, fn sound ->
        [
          {sound.start, @on_rank, {:on, [channel, sound.midi, @note_on_velocity]}},
          {sound.start + sound.ticks, @off_rank,
           {:off, [channel, sound.midi, @note_off_velocity]}}
        ]
      end)

    track([
      {0, @meta_rank, {:seq_name, name}},
      {0, @meta_rank, {:program, [channel, program]}} | notes
    ])
  end

  # A track per part. A note with no part (or one the score doesn't have)
  # goes on the first part's track; a score with no parts gets one track,
  # named after its instrument.
  defp part_tracks(%Score{parts: []} = score, sounds) do
    program = Score.instrument(score)
    [part_track(Samples.instrument!(program).name, 0, program, sounds)]
  end

  defp part_tracks(%Score{parts: [first | _others] = parts}, sounds) do
    ids = MapSet.new(parts, & &1.id)

    owner = fn %Sound{part_id: id} ->
      case MapSet.member?(ids, id) do
        true -> id
        false -> first.id
      end
    end

    by_part = Enum.group_by(sounds, owner)

    parts
    |> Enum.zip(part_channels(length(parts)))
    |> Enum.map(fn {%Part{} = part, channel} ->
      part_track(part.name, channel, part.instrument, Map.get(by_part, part.id, []))
    end)
  end

  defp payload(composition, version) do
    %Import{
      name: composition.name,
      composition: Map.take(composition, @credit_fields),
      key: %{sf: version.key.sf, mode: version.key.mode},
      version:
        version
        |> Map.take(@version_fields -- [:score])
        |> Map.put(:score, Ecto.embedded_dump(version.score || Score.new(), :json))
    }
  end

  # The starting tempo, each mark, and a rit. or accel. as a step on every
  # beat (until the next change takes over), ending on its end tempo.
  defp tempo_events(version) do
    changes = Enum.sort_by((version.score || Score.new()).tempos, & &1.tick)
    next_ticks = Enum.map(tl(changes ++ [nil]), &(&1 && &1.tick))

    steps =
      changes
      |> Enum.zip(next_ticks)
      |> Enum.flat_map(fn {change, next_tick} -> tempo_steps(change, next_tick) end)

    for {tick, bpm} <- [{0, version.tempo_bpm} | steps] do
      {tick, @meta_rank, {:tempo, [round(@microseconds_per_minute / bpm)]}}
    end
  end

  defp tempo_steps(%TempoChange{to_tick: nil} = change, _next_tick),
    do: [{change.tick, change.bpm}]

  defp tempo_steps(%TempoChange{} = change, next_tick) do
    stop = min(change.to_tick, next_tick || change.to_tick)
    span = change.to_tick - change.tick

    beats =
      for tick <- change.tick..(stop - 1)//@ppq do
        {tick, change.bpm + (change.to_bpm - change.bpm) * (tick - change.tick) / span}
      end

    if stop == change.to_tick, do: beats ++ [{stop, change.to_bpm}], else: beats
  end

  # The metronome clicks once per felt beat.
  defp time_signature(num, den) do
    beat = Context.beam_group_ticks(%Context{time_num: num, time_den: den})
    clocks_per_click = max(div(beat * @midi_clocks_per_quarter, @ppq), 1)
    <<num, log2(den), clocks_per_click, @thirty_seconds_per_quarter>>
  end

  # Absolute `{tick, rank, {name, values}}` events into a delta-time track.
  defp track(events) do
    {deltas, _last_tick} =
      events
      |> Enum.sort_by(fn {tick, rank, _event} -> {tick, rank} end)
      |> Enum.map_reduce(0, fn {tick, _rank, {name, values}}, previous ->
        {{name, tick - previous, values}, tick}
      end)

    {:track, deltas ++ [{:track_end, 0, []}]}
  end

  defp write(file) do
    path = Path.join(System.tmp_dir!(), "draw_music_#{Ecto.UUID.generate()}.mid")

    try do
      with :ok <- MidiFile.write(file, path), do: File.read(path)
    after
      File.rm(path)
    end
  end
end
