defmodule DrawMusicWeb.EditorSupport.Geometry do
  @moduledoc """
  What the score's `.ScoreCanvas` hook needs to turn a pointer position into a
  musical one, and to draw the armed item as the cursor: JSON payloads
  built from the engraved layout (`DrawMusicWeb.EditorSupport.Geometry.Payload`)
  and the armed item (`DrawMusicWeb.EditorSupport.Geometry.ArmedPayload`).
  """

  alias DrawMusic.Engraving.{Engraved, MeasureGeometry, Rests, Staff, StaffPlace}
  alias DrawMusic.Music.{Chords, Context, Duration, Pitch, Staves}
  alias DrawMusicWeb.EditorSupport.{Armed, Arming}
  alias DrawMusicWeb.ScoreComponents

  alias DrawMusicWeb.EditorSupport.Geometry.{
    ArmedPayload,
    ChordShape,
    Payload,
    StaffPayload,
    SystemPayload
  }

  # The octave a scale-degree chord is worked out in; only its shape is sent.
  @sample_octave 4

  @doc """
  The armed item for the hook: what to draw as the cursor and the time grid
  of its placement zones (`DrawMusic.Music.Context.zone_ticks/2`), or nil
  when nothing is armed.
  """
  @spec armed(Armed.t() | nil, Context.t()) :: ArmedPayload.t() | nil
  def armed(nil, _ctx), do: nil

  def armed(%Armed{} = armed, %Context{} = ctx) do
    %ArmedPayload{
      kind: armed.kind,
      value: armed.value,
      dots: armed.dots,
      alter: armed.alter,
      glyph: Arming.cursor_glyph(armed),
      grid: Context.zone_ticks(ctx, Duration.ticks(armed.value, armed.dots)),
      ticks: Duration.ticks(armed.value, armed.dots),
      chord: chord_shape(armed.chord, ctx)
    }
  end

  @doc "The geometry of an engraved layout, read against `ctx`."
  @spec encode(Engraved.t(), Context.t()) :: Payload.t()
  def encode(%Engraved{systems: [first | _others] = systems}, %Context{} = ctx) do
    %Payload{
      systems:
        for system <- systems do
          %SystemPayload{
            y: system.y,
            width: system.width,
            measures: Enum.map(system.measures, &by_key/1)
          }
        end,
      staves: Enum.map(hd(first.measures).stack, &staff_payload/1),
      padding: ScoreComponents.padding(),
      sf: ctx.sf,
      ppq: Duration.ppq(),
      bar_rest_width: Rests.bar_rest_width()
    }
  end

  # A measure's staves as the browser names them: by key.
  defp by_key(%MeasureGeometry{} = geom) do
    %{
      geom
      | columns: Enum.map(geom.columns, &%{&1 | staves: keys(&1.staves)}),
        bar_rests: keys(geom.bar_rests)
    }
  end

  defp chord_shape({:quality, quality}, _ctx) do
    %ChordShape{
      kind: :quality,
      tones: Enum.map(Chords.intervals(quality), &Tuple.to_list/1),
      suffix: Chords.name(quality)
    }
  end

  defp chord_shape({:degree, degree}, %Context{sf: sf, mode: mode}) do
    {tonic, _pitch_class} = Pitch.tonic(sf, mode)
    root_letter = Integer.mod(tonic + degree - 1, Pitch.steps_per_octave())
    root_step = Pitch.step(root_letter, @sample_octave)
    {:ok, pitches} = Chords.diatonic(sf, mode, root_step)

    %ChordShape{
      kind: :degree,
      root_letter: root_letter,
      tones: for({step, alter} <- pitches, do: [step - root_step, alter]),
      suffix: degree_suffix(Chords.quality_of(pitches)),
      numeral: Chords.numeral(mode, degree)
    }
  end

  defp chord_shape(nil, _ctx), do: nil

  defp degree_suffix(nil), do: ""
  defp degree_suffix(quality), do: Chords.name(quality)

  defp keys(staves), do: Enum.map(staves, &Staves.key/1)

  defp staff_payload(%StaffPlace{staff: {part_id, _kind} = staff} = place) do
    %StaffPayload{
      key: Staves.key(staff),
      part: part_id,
      top: place.top,
      top_step: Staff.top_step(place)
    }
  end
end
