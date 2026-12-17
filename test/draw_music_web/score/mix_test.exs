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

    assert Mix.part(mix, flute.id) ==
             %PartMix{muted?: false, solo?: false, volume_percent: 100, hear_as: nil}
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

  describe "Hear as for all parts" do
    test "each part's own until one is changed", %{flute: flute, piano: piano} do
      assert Mix.hear_as(Mix.new(), [flute, piano]) == nil
    end

    test "one instrument for every part, then mixed once one differs", %{
      flute: flute,
      piano: piano
    } do
      mix = Mix.hear_all_as(Mix.new(), [flute, piano], 40)
      assert Mix.part(mix, flute.id).hear_as == 40
      assert Mix.hear_as(mix, [flute, piano]) == 40

      mix = Mix.put(mix, piano.id, %{Mix.part(mix, piano.id) | hear_as: nil})
      assert Mix.hear_as(mix, [flute, piano]) == :mixed
    end

    test "setting every part keeps their other settings", %{flute: flute, piano: piano} do
      mix =
        Mix.new()
        |> Mix.put(flute.id, %PartMix{muted?: true})
        |> Mix.hear_all_as([flute, piano], 40)
        |> Mix.hear_all_as([flute, piano], nil)

      assert Mix.part(mix, flute.id) == %PartMix{muted?: true}
      assert Mix.hear_as(mix, [flute, piano]) == nil
    end
  end
end
