defmodule DrawMusicWeb.Score.PartSoundsTest do
  use ExUnit.Case, async: true

  alias DrawMusic.Music.{Part, Score}
  alias DrawMusicWeb.Score.{Mix, PartMix, PartSound, PartSounds}

  setup do
    %{flute: Part.new(73), piano: Part.grand(0)}
  end

  test "each part sounds as its own instrument", %{flute: flute, piano: piano} do
    sounds = PartSounds.for_score(%{Score.new() | parts: [flute, piano]}, Mix.new())

    assert programs(sounds) == %{flute.id => 73, piano.id => 0}
    assert sounds.default.program == 73
  end

  test "a part heard as another instrument; the others keep their own", %{
    flute: flute,
    piano: piano
  } do
    mix = Mix.put(Mix.new(), flute.id, %PartMix{hear_as: 42})
    sounds = PartSounds.for_score(%{Score.new() | parts: [flute, piano]}, mix)

    assert programs(sounds) == %{flute.id => 42, piano.id => 0}
    # A note from before parts sounds as the first part does.
    assert sounds.default.program == 42
  end

  test "a part added after All parts plays on its own instrument", %{flute: flute, piano: piano} do
    violin = Part.new(40)
    mix = Mix.hear_all_as(Mix.new(), [flute, piano], 42)
    sounds = PartSounds.for_score(%{Score.new() | parts: [flute, piano, violin]}, mix)

    assert programs(sounds) == %{flute.id => 42, piano.id => 42, violin.id => 40}
    assert Mix.hear_as(mix, [flute, piano, violin]) == :mixed
  end

  # What the transport compares to stop for a new Hear as: the programs,
  # not whether samples were installed meanwhile.
  test "programs are each part's program, and the default's", %{flute: flute, piano: piano} do
    mix = Mix.put(Mix.new(), piano.id, %PartMix{hear_as: 40})
    sounds = PartSounds.for_score(%{Score.new() | parts: [flute, piano]}, mix)

    assert PartSounds.programs(sounds) == %{flute.id => 73, piano.id => 40, default: 73}
  end

  test "a score with no parts plays on the piano" do
    sounds = PartSounds.for_score(%{Score.new() | parts: []}, Mix.new())

    assert sounds.parts == %{}
    assert sounds.default.program == 0
  end

  test "each part carries its volume and whether it sounds", %{flute: flute, piano: piano} do
    mix =
      Mix.new()
      |> Mix.put(flute.id, %PartMix{volume_percent: 30})
      |> Mix.put(piano.id, %PartMix{muted?: true})

    sounds = PartSounds.for_score(%{Score.new() | parts: [flute, piano]}, mix)

    assert %PartSound{volume_percent: 30, audible?: true} = sounds.parts[flute.id]
    assert %PartSound{volume_percent: 100, audible?: false} = sounds.parts[piano.id]
  end

  test "a solo on a part no longer there silences no one", %{flute: flute, piano: piano} do
    mix = Mix.put(Mix.new(), flute.id, %PartMix{solo?: true})
    sounds = PartSounds.for_score(%{Score.new() | parts: [piano]}, mix)

    assert sounds.parts[piano.id].audible?
  end

  test "the browser reads volume_percent and audible" do
    flute = Part.new(73)
    sounds = PartSounds.for_score(%{Score.new() | parts: [flute]}, Mix.new())

    assert %{"volume_percent" => 100, "audible" => true, "source" => %{"program" => 73}} =
             sounds |> Jason.encode!() |> Jason.decode!() |> get_in(["parts", flute.id])
  end

  defp programs(%PartSounds{parts: parts}) do
    Map.new(parts, fn {id, %PartSound{source: source}} -> {id, source.program} end)
  end
end
