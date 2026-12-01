defmodule DrawMusic.Library.ArrangementsTest do
  @moduledoc """
  Every version is in an arrangement of its key (one grand part on its
  instrument, for now), numbered within it, and found by its address.
  """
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

  test "saving a new instrument moves the version to that instrument's arrangement, under its next number",
       %{scope: scope} do
    version = scope |> version_fixture() |> Repo.preload(key: :composition)

    {:ok, _violin} =
      Library.save_new_version(scope, version.key, version_attrs(%{instrument: 40}))

    {:ok, saved} = Library.save_version(scope, version, %{instrument: 40})

    assert saved.arrangement.signature == "40:grand"
    assert saved.number == 2
  end

  test "each arrangement numbers its own versions", %{scope: scope} do
    piano = version_fixture(scope)
    {:ok, flute} = Library.save_new_version(scope, piano.key, version_attrs(%{instrument: 73}))
    {:ok, piano2} = Library.save_new_version(scope, piano.key, version_attrs())

    assert {piano.number, flute.number, piano2.number} == {1, 1, 2}
  end

  describe "addresses" do
    test "the grand piano arrangement has no slug; others are named after their parts",
         %{scope: scope} do
      piano = version_fixture(scope)
      {:ok, flute} = Library.save_new_version(scope, piano.key, version_attrs(%{instrument: 73}))

      assert piano.arrangement.slug == nil
      assert flute.arrangement.slug == "flute"
    end

    test "a version is found by its key, arrangement and number", %{scope: scope} do
      piano = version_fixture(scope)
      {:ok, flute} = Library.save_new_version(scope, piano.key, version_attrs(%{instrument: 73}))
      id = piano.key.composition.id

      assert Library.get_version_by_number!(scope, id, {0, :major}, nil, 1).id == piano.id
      assert Library.get_version_by_number!(scope, id, {0, :major}, "flute", 1).id == flute.id
    end

    test "an old short address still finds a version whose number is the only one in its key",
         %{scope: scope} do
      piano = version_fixture(scope)
      {:ok, _piano2} = Library.save_new_version(scope, piano.key, version_attrs())
      {:ok, flute} = Library.save_new_version(scope, piano.key, version_attrs(%{instrument: 73}))
      flute = flute |> Ecto.Changeset.change(number: 3) |> Repo.update!()

      found = Library.get_version_by_number!(scope, piano.key.composition.id, {0, :major}, nil, 3)
      assert found.id == flute.id
    end

    test "a short address matching versions in two other arrangements finds none",
         %{scope: scope} do
      piano = version_fixture(scope)
      {:ok, _flute} = Library.save_new_version(scope, piano.key, version_attrs(%{instrument: 73}))

      {:ok, _violin} =
        Library.save_new_version(scope, piano.key, version_attrs(%{instrument: 40}))

      id = piano.key.composition.id

      assert Library.get_version_by_number!(scope, id, {0, :major}, nil, 1).id == piano.id

      Repo.delete!(piano)

      assert_raise Ecto.NoResultsError, fn ->
        Library.get_version_by_number!(scope, id, {0, :major}, nil, 1)
      end
    end
  end

  test "an arrangement is named after its parts, in score order" do
    named = fn names ->
      Arrangement.name(%Arrangement{parts: Enum.map(names, &%Part{name: &1})})
    end

    assert named.(["Flute"]) == "Flute"
    assert named.(["Flute", "Piano"]) == "Flute and Piano"
    assert named.(["Flute", "Oboe", "Piano"]) == "Flute, Oboe and Piano"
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
