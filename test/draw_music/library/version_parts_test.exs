defmodule DrawMusic.Library.VersionPartsTest do
  @moduledoc """
  A version's score always has its parts: written with them, given one
  grand part on the version's instrument when saved before parts, and kept
  through edits that rebuild the measures. The version's instrument is its
  first part's.
  """
  use DrawMusic.DataCase, async: true

  import DrawMusic.AccountsFixtures
  import DrawMusic.LibraryFixtures

  alias DrawMusic.Library
  alias DrawMusic.Library.Version
  alias DrawMusic.Music.{Context, Editing, Part, Score}

  setup do
    %{scope: user_scope_fixture()}
  end

  test "a saved version's score has one grand part on its instrument", %{scope: scope} do
    version = version_fixture(scope, version: %{instrument: 73})

    assert [%Part{name: "Flute", instrument: 73, layout: :grand}] = version.score.parts
  end

  test "the parts decide the instrument: a new instrument alone changes neither", %{
    scope: scope
  } do
    version = scope |> version_fixture() |> Repo.preload(key: :composition)
    parts = version.score.parts

    {:ok, saved} = Library.save_version(scope, version, %{instrument: 40})

    assert saved.score.parts == parts
    assert saved.instrument == 0
  end

  test "a score saved before parts is given its part when read", %{scope: scope} do
    version = version_fixture(scope, version: %{instrument: 73})
    forget_parts(version)

    read = Library.get_version!(scope, version.id)

    assert [%Part{instrument: 73, layout: :grand}] = read.score.parts
  end

  test "the editor's blank draft has the piano's part" do
    assert [%Part{instrument: 0, layout: :grand}] =
             Version.with_parts(%Version{score: Score.new()}).score.parts
  end

  test "a changed time signature keeps the score's parts" do
    score = Score.with_parts(Score.new(2), 73)

    {:ok, rebarred} = Editing.rebar_to(score, %Context{}, %Context{time_num: 3})

    assert rebarred.parts == score.parts
  end

  test "a grand part has a treble and a bass staff; other layouts have their one" do
    assert Part.staves(Part.grand(0)) == [:treble, :bass]
    assert Part.staves(:alto) == [:alto]
    assert Part.staves(:treble_8vb) == [:treble_8vb]
  end

  # Stores the score as it was before parts: without them.
  defp forget_parts(%Version{} = version) do
    Repo.query!(
      "UPDATE composition_versions SET score = score - 'parts' WHERE id = $1",
      [Ecto.UUID.dump!(version.id)]
    )
  end
end
