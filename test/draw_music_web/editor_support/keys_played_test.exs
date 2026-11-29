defmodule DrawMusicWeb.EditorSupport.KeysPlayedTest do
  use ExUnit.Case, async: true

  alias DrawMusicWeb.EditorSupport.KeysPlayed

  test "takes the keys, and how long they were held when the browser timed them" do
    assert KeysPlayed.parse(%{"notes" => [60, 64]}) ==
             {:ok, %KeysPlayed{midis: [60, 64], held_ms: nil}}

    assert KeysPlayed.parse(%{"notes" => [60], "held_ms" => 450}) ==
             {:ok, %KeysPlayed{midis: [60], held_ms: 450}}
  end

  test "refuses anything that isn't keys a keyboard could send" do
    for params <- [
          %{},
          %{"notes" => []},
          %{"notes" => [128]},
          %{"notes" => ["60"]},
          %{"notes" => [60], "held_ms" => -1},
          %{"notes" => [60], "held_ms" => "long"},
          %{"notes" => Enum.to_list(40..70)}
        ] do
      assert KeysPlayed.parse(params) == :error, inspect(params)
    end
  end
end
