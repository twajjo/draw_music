defmodule DrawMusic.MidiCodec.TrackParts do
  @moduledoc """
  The parts a plain MIDI file (one without our JSON) is written for, with
  their notes on their staves, for `DrawMusic.MidiCodec.Reader`.

    * Each channel of each track with notes is a part on the channel's
      first program (0 if it sets none), with that instrument's usual
      staves (`DrawMusic.Music.Part.new/1`). Drums (channel 10) are left
      out.
    * A part takes its track's name, unless the track holds several
      parts, has no name, or bears the piece's name; then the
      instrument's.
    * Two neighbouring parts on the same instrument played with two hands
      (keyboards, organs, accordions, harp), the first sounding higher,
      are one player's hands: they make one part, the first on treble and
      the second on bass. Two flutes, or a choir's voices, stay parts of
      their own.
    * A grand-staff part's notes are otherwise split at middle C.
    * Past the sixteen parts a score may have, the sixteenth becomes a
      piano holding the rest too: its own hands keep their staves, the
      rest split at middle C. (A staff with more at once than its four
      voices hold still drops chords, as anywhere in import.)
    * A part's name is cut to the length a part name may have, and a name
      that isn't UTF-8 is read as Latin-1.
  """

  alias DrawMusic.MidiCodec.Format
  alias DrawMusic.Music.{Duration, Part, Pitch}
  alias DrawMusic.Music.Editing.Parts

  @percussion_channel Format.percussion_channel()
  @max_parts Parts.max_parts()
  # The shortest note: one grid step.
  @grid Duration.ticks(:sixty_fourth)
  # GM's piano: for a channel that sets no program, and for the last part
  # once there are too many.
  @piano 0
  # The programs one player plays with two hands, on a grand staff:
  # keyboards, organs, accordions and the harp.
  @two_handed Enum.concat([0..8, 16..20, [21, 23, 46]])

  @typedoc "A played note: its MIDI key, start and length, in our ticks."
  @type note :: {0..127, non_neg_integer(), pos_integer()}

  # A player: its name (nil for the instrument's), its program, and its
  # notes, as one list, or two for two hands (right, then left).
  @typep player :: {String.t() | nil, 0..127, [[note()]]}

  @typedoc "A track's events, at absolute ticks: `{tick, name, values}`."
  @type track :: [{non_neg_integer(), atom(), term()}]

  @doc """
  The parts of `tracks` (absolute ticks, `division` ticks a quarter), each
  with its notes by staff. `piece_name` is the piece's own name, which no
  part takes.
  """
  @spec parts([track()], pos_integer(), String.t() | nil) ::
          [{Part.t(), [{Part.staff_kind(), [note()]}]}]
  def parts(tracks, division, piece_name) do
    tracks
    |> Enum.flat_map(&players(&1, division, piece_name))
    |> join_hands()
    |> cap()
    |> Enum.map(&to_part/1)
  end

  # Past the last part a score may have, the rest play in it.
  @spec cap([player()]) :: [player()]
  defp cap(players) when length(players) > @max_parts do
    {kept, [last | extras]} = Enum.split(players, @max_parts - 1)
    [right, left] = hands(last)
    extra_notes = for {_name, _program, notes} <- extras, note <- Enum.concat(notes), do: note
    {high, low} = split_at_middle_c(extra_notes)
    kept ++ [{nil, @piano, [right ++ high, left ++ low]}]
  end

  defp cap(players), do: players

  # A player's notes as two hands: its own, or split at middle C.
  defp hands({_name, _program, [right, left]}), do: [right, left]

  defp hands({_name, _program, [notes]}) do
    {high, low} = split_at_middle_c(notes)
    [high, low]
  end

  # Two hands: neighbours on one two-handed instrument, the first higher.
  defp hands?({_name, program, [right]}, {_other, program, [left]})
       when program in @two_handed do
    mean_key(right) > mean_key(left)
  end

  defp hands?(_first, _second), do: false

  defp join_hands([first, second | rest]) do
    case hands?(first, second) do
      true ->
        {_name, program, [right]} = first
        {_other, _program, [left]} = second
        [{nil, program, [right, left]} | join_hands(rest)]

      false ->
        [first | join_hands([second | rest])]
    end
  end

  defp join_hands(players), do: players

  defp mean_key(notes) do
    Enum.sum_by(notes, fn {key, _start, _ticks} -> key end) / length(notes)
  end

  # The track's name, unless it is empty or the piece's.
  defp part_name(track, piece_name) do
    Enum.find_value(track, fn
      {_tick, :seq_name, bytes} ->
        case Format.text(bytes) do
          ^piece_name -> nil
          nil -> nil
          name -> String.slice(name, 0, Part.max_name_length())
        end

      _event ->
        nil
    end)
  end

  # A note or program event on a channel other than the drums'.
  defp pitched?({_tick, name, [channel | _values]})
       when name in [:on, :off, :program] and channel != @percussion_channel do
    true
  end

  defp pitched?(_event), do: false

  # Notes from on/off pairs, as `{channel, note}`. A note never let go
  # lasts to the track's end.
  defp played_notes(events, division, last_tick) do
    {notes, open} =
      Enum.reduce(events, {[], %{}}, fn
        {tick, :on, [channel, key, _vel]}, {notes, open} ->
          {notes, Map.update(open, {channel, key}, [tick], &(&1 ++ [tick]))}

        {tick, :off, [channel, key, _vel]}, {notes, open} ->
          case Map.get(open, {channel, key}, []) do
            [] ->
              {notes, open}

            [start | rest] ->
              {[{channel, key, start, tick} | notes], Map.put(open, {channel, key}, rest)}
          end

        _event, acc ->
          acc
      end)

    dangling =
      for {{channel, key}, starts} <- open, start <- starts, do: {channel, key, start, last_tick}

    for {channel, key, on, off} <- Enum.reverse(notes) ++ dangling, Pitch.in_range?(key) do
      start = Format.quantize(on, division)
      {channel, {key, start, max(Format.quantize(off, division) - start, @grid)}}
    end
  end

  # One player per channel of the track with notes.
  defp players(track, division, piece_name) do
    last_tick =
      track
      |> Enum.map(&elem(&1, 0))
      |> Enum.max(fn -> 0 end)

    events = Enum.filter(track, &pitched?/1)

    by_channel =
      Enum.group_by(played_notes(events, division, last_tick), &elem(&1, 0), &elem(&1, 1))

    channels = Enum.sort(Map.keys(by_channel))

    name =
      case channels do
        [_one] -> part_name(track, piece_name)
        _several -> nil
      end

    for channel <- channels do
      {name, program(events, channel), [Map.fetch!(by_channel, channel)]}
    end
  end

  defp program(events, channel) do
    Enum.find_value(events, @piano, fn
      {_tick, :program, [^channel, program]} -> program
      _event -> nil
    end)
  end

  defp split_at_middle_c(notes) do
    Enum.split_with(notes, fn {key, _start, _ticks} -> key >= Pitch.middle_c() end)
  end

  defp staves(:grand, hands) do
    [treble, bass] = hands({nil, @piano, hands})
    [treble: treble, bass: bass]
  end

  defp staves(layout, hands), do: [{layout, Enum.concat(hands)}]

  defp to_part({name, program, hands}) do
    part = Part.new(program)
    part = %{part | name: name || part.name}
    {part, staves(part.layout, hands)}
  end
end
