defmodule DrawMusicWeb.Score.MixTest do
  use ExUnit.Case, async: true

  alias DrawMusic.Music.Part
  alias DrawMusicWeb.Score.{Mix, PartMix}

  setup do
    %{flute: Part.new(73), piano: Part.grand(0)}
  end

  test "every part sounds, at full volume, until mixed", %{flute: flute} do
    mix = Mix.new()

    assert Mix.audible?(mix, flute.id)
    assert Mix.part(mix, flute.id) == %PartMix{muted?: false, solo?: false, volume_percent: 100}
  end

  test "a muted part is silent", %{flute: flute, piano: piano} do
    mix = Mix.put(Mix.new(), flute.id, %PartMix{muted?: true})

    refute Mix.audible?(mix, flute.id)
    assert Mix.audible?(mix, piano.id)
  end

  test "a solo silences the parts not soloed", %{flute: flute, piano: piano} do
    mix = Mix.put(Mix.new(), flute.id, %PartMix{solo?: true})

    assert Mix.audible?(mix, flute.id)
    refute Mix.audible?(mix, piano.id)
  end

  test "a part both muted and soloed is silent", %{flute: flute, piano: piano} do
    mix = Mix.put(Mix.new(), flute.id, %PartMix{solo?: true, muted?: true})

    refute Mix.audible?(mix, flute.id)
    refute Mix.audible?(mix, piano.id)
  end

  test "parts no longer there drop out; their solo silences no one", %{flute: flute, piano: piano} do
    mix =
      Mix.new()
      |> Mix.put(flute.id, %PartMix{solo?: true})
      |> Mix.for_parts([piano])

    assert Mix.audible?(mix, piano.id)
    assert mix.parts == %{}
  end

  test "a part keeps its mix while it stays", %{flute: flute, piano: piano} do
    mix =
      Mix.new()
      |> Mix.put(piano.id, %PartMix{volume_percent: 40})
      |> Mix.for_parts([flute, piano])

    assert Mix.part(mix, piano.id).volume_percent == 40
  end
end
