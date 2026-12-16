defmodule DrawMusic.MidiCodec.Format do
  @moduledoc """
  The values the MIDI writer and reader share (`DrawMusic.MidiCodec.Writer`,
  `DrawMusic.MidiCodec.Reader`): what our files carry, and the MIDI facts
  both sides read the same way.
  """

  alias DrawMusic.Music.Duration

  @credit_fields [:subtitle, :composer, :arranger, :lyricist, :copyright, :notes]
  @microseconds_per_minute 60_000_000
  # General MIDI's drums: channel 10, 0-based.
  @percussion_channel 9
  # Our sequencer-specific event: manufacturer id 0x7D (non-commercial),
  # our name, and the payload's version.
  @signature <<0x7D, "DRAWMUSIC", 1>>
  @version_fields [
    :label,
    :time_num,
    :time_den,
    :time_symbol,
    :tempo_bpm,
    :tempo_text,
    :pickup_ticks,
    :instrument,
    :score
  ]

  @doc "The composition fields our files carry."
  @spec credit_fields() :: [atom()]
  def credit_fields, do: @credit_fields

  @doc "Microseconds in a minute, for tempo events (microseconds per quarter)."
  @spec microseconds_per_minute() :: pos_integer()
  def microseconds_per_minute, do: @microseconds_per_minute

  @doc "The key signature event's mode byte."
  @spec mode_byte(:major | :minor) :: 0 | 1
  def mode_byte(:major), do: 0
  def mode_byte(:minor), do: 1

  @doc "The drum channel (0-based), which holds no pitched part."
  @spec percussion_channel() :: 0..15
  def percussion_channel, do: @percussion_channel

  @doc "Ticks per quarter in the files we write (our own resolution)."
  @spec ppq() :: pos_integer()
  def ppq, do: Duration.ppq()

  @doc """
  A file's `tick` (`division` ticks a quarter) in our ticks, rounded to the
  nearest 64th.
  """
  @spec quantize(non_neg_integer(), pos_integer()) :: non_neg_integer()
  def quantize(tick, division) do
    grid = Duration.ticks(:sixty_fourth)
    round(tick * Duration.ppq() / division / grid) * grid
  end

  @doc "The start of our sequencer-specific event's data."
  @spec signature() :: binary()
  def signature, do: @signature

  @doc """
  A text event's bytes as trimmed text, or nil when blank. Bytes that
  aren't UTF-8 are read as Latin-1, as older programs wrote them.
  """
  @spec text(iodata()) :: String.t() | nil
  def text(bytes) do
    binary = IO.iodata_to_binary(bytes)

    utf8 =
      case String.valid?(binary) do
        true -> binary
        false -> :unicode.characters_to_binary(binary, :latin1)
      end

    trimmed = String.trim(utf8)

    case trimmed do
      "" -> nil
      text -> text
    end
  end

  @doc "The version fields our files carry."
  @spec version_fields() :: [atom()]
  def version_fields, do: @version_fields
end
