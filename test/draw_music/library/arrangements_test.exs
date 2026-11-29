defmodule DrawMusic.Library.ArrangementsTest do
  @moduledoc "Every version is in an arrangement of its key: one grand part on its instrument, for now."
  use DrawMusic.DataCase, async: true

  import DrawMusic.AccountsFixtures
  import DrawMusic.LibraryFixtures

  alias DrawMusic.Library
  alias DrawMusic.Library.Arrangement
  alias DrawMusic.Music.Part

  setup do
    %{scope: user_scope_fixture()}
  end

  test "a new composition's version is in a one-part arrangement on its instrument",
       %{scope: scope} do
    version = version_fixture(scope, version: %{instrument: 73})
    arrangement = Repo.get!(Arrangement, version.arrangement_id)

    assert arrangement.key_id == version.key_id
    assert [%Part{name: "Flute", instrument: 73, layout: :grand}] = arrangement.parts
    assert arrangement.signature == "73:grand"
  end

  test "versions on the same instrument share their arrangement; another instrument has its own",
       %{scope: scope} do
    version = version_fixture(scope)
    {:ok, same} = Library.save_new_version(scope, version.key, version_attrs())
    {:ok, flute} = Library.save_new_version(scope, version.key, version_attrs(%{instrument: 73}))

    assert same.arrangement_id == version.arrangement_id
    refute flute.arrangement_id == version.arrangement_id
  end

  test "saving a new instrument moves the version to that instrument's arrangement",
       %{scope: scope} do
    version = scope |> version_fixture() |> Repo.preload(key: :composition)
    {:ok, saved} = Library.save_version(scope, version, %{instrument: 40})

    assert Repo.get!(Arrangement, saved.arrangement_id).signature == "40:grand"
  end

  test "an arrangement needs at least one part" do
    refute Arrangement.changeset(%Arrangement{}, %{parts: []}).valid?
  end

  test "the signature leaves out the names: the same instruments are the same arrangement" do
    flute = %Part{name: "Flute", instrument: 73, layout: :treble}
    piano = %Part{name: "Piano", instrument: 0, layout: :grand}

    assert Part.signature([flute, piano]) == "73:treble|0:grand"
    assert Part.signature([%{flute | name: "Fl. I"}, piano]) == Part.signature([flute, piano])
  end
end
