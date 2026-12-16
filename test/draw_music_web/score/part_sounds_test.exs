defmodule DrawMusicWeb.Score.PartSoundsTest do
  use ExUnit.Case, async: true

  alias DrawMusic.Music.{Part, Score}
  alias DrawMusicWeb.Score.{Mix, PartMix, PartSound, PartSounds}

  setup do
    %{flute: Part.new(73), piano: Part.grand(0)}
  end

  test "each part sounds as its own instrument", %{flute: flute, piano: piano} do
    sounds = PartSounds.for_score(%{Score.new() | parts: [flute, piano]}, nil, Mix.new())

    assert programs(sounds) == %{flute.id => 73, piano.id => 0}
    assert sounds.default.program == 73
  end

  test "hear all parts as one instrument, a part added later too", %{flute: flute, piano: piano} do
    violin = Part.new(40)
    score = %{Score.new() | parts: [flute, piano]}

    sounds = PartSounds.for_score(score, 42, Mix.new())
    assert programs(sounds) == %{flute.id => 42, piano.id => 42}
    assert sounds.default.program == 42

    sounds = PartSounds.for_score(%{score | parts: [flute, piano, violin]}, 42, Mix.new())
    assert programs(sounds)[violin.id] == 42
  end

  test "a score with no parts plays on the piano" do
    sounds = PartSounds.for_score(%{Score.new() | parts: []}, nil, Mix.new())

    assert sounds.parts == %{}
    assert sounds.default.program == 0
  end

  test "each part carries its volume and whether it sounds", %{flute: flute, piano: piano} do
    mix =
      Mix.new()
      |> Mix.put(flute.id, %PartMix{volume_percent: 30})
      |> Mix.put(piano.id, %PartMix{muted?: true})

    sounds = PartSounds.for_score(%{Score.new() | parts: [flute, piano]}, nil, mix)

    assert %PartSound{volume_percent: 30, audible?: true} = sounds.parts[flute.id]
    assert %PartSound{volume_percent: 100, audible?: false} = sounds.parts[piano.id]
  end

  test "a solo on a part no longer there silences no one", %{flute: flute, piano: piano} do
    mix = Mix.put(Mix.new(), flute.id, %PartMix{solo?: true})
    sounds = PartSounds.for_score(%{Score.new() | parts: [piano]}, nil, mix)

    assert sounds.parts[piano.id].audible?
  end

  test "the browser reads volume_percent and audible" do
    flute = Part.new(73)
    sounds = PartSounds.for_score(%{Score.new() | parts: [flute]}, nil, Mix.new())

    assert %{"volume_percent" => 100, "audible" => true, "source" => %{"program" => 73}} =
             sounds |> Jason.encode!() |> Jason.decode!() |> get_in(["parts", flute.id])
  end

  defp programs(%PartSounds{parts: parts}) do
    Map.new(parts, fn {id, %PartSound{source: source}} -> {id, source.program} end)
  end
end
