defmodule DrawMusic.Music.PartTest do
  use ExUnit.Case, async: true

  alias DrawMusic.Music.Part

  test "a new part takes its instrument's name, short name and staff" do
    part = Part.new(41)

    assert %Part{name: "Viola", short_name: "Vla.", instrument: 41, layout: :alto} = part
    assert {:ok, _uuid} = Ecto.UUID.cast(part.id)
    assert Part.new(41).id != part.id
  end
end
