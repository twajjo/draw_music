defmodule DrawMusicWeb.Score.PartSoundsTest do
  use ExUnit.Case, async: true

  alias DrawMusic.Music.{Part, Score}
  alias DrawMusicWeb.Score.PartSounds

  setup do
    %{flute: Part.new(73), piano: Part.grand(0)}
  end

  test "each part sounds as its own instrument", %{flute: flute, piano: piano} do
    sounds = PartSounds.for_score(%{Score.new() | parts: [flute, piano]}, nil)

    assert programs(sounds) == %{flute.id => 73, piano.id => 0}
    assert sounds.default.program == 73
  end

  test "hear all parts as one instrument, a part added later too", %{flute: flute, piano: piano} do
    violin = Part.new(40)
    score = %{Score.new() | parts: [flute, piano]}

    sounds = PartSounds.for_score(score, 42)
    assert programs(sounds) == %{flute.id => 42, piano.id => 42}
    assert sounds.default.program == 42

    sounds = PartSounds.for_score(%{score | parts: [flute, piano, violin]}, 42)
    assert programs(sounds)[violin.id] == 42
  end

  test "a score with no parts plays on the piano" do
    sounds = PartSounds.for_score(%{Score.new() | parts: []}, nil)

    assert sounds.parts == %{}
    assert sounds.default.program == 0
  end

  defp programs(%PartSounds{parts: parts}) do
    Map.new(parts, fn {id, source} -> {id, source.program} end)
  end
end
