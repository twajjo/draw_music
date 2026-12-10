defmodule DrawMusic.Library.SavingPartsTest do
  @moduledoc """
  A version is saved with its score's parts: they decide its arrangement,
  and its playback instrument is its first part's. A version's parts are
  fixed once saved: a change of instruments or layouts saves only as a new
  version (or composition); renaming a part saves in place.
  """
  use DrawMusic.DataCase, async: true

  import DrawMusic.AccountsFixtures
  import DrawMusic.LibraryFixtures

  alias DrawMusic.Library
  alias DrawMusic.Library.Version
  alias DrawMusic.Music.{Part, Score}

  setup do
    flute = Part.new(73)
    piano = Part.grand(0)

    %{
      scope: user_scope_fixture(),
      duet: %{Score.new() | parts: [flute, piano]},
      flute: flute,
      piano: piano
    }
  end

  test "a new composition keeps its score's parts; its instrument is the first part's", ctx do
    version = version_fixture(ctx.scope, version: %{score: ctx.duet})

    assert Enum.map(version.score.parts, & &1.instrument) == [73, 0]
    assert version.instrument == 73
    assert version.arrangement.signature == Part.signature([ctx.flute, ctx.piano])
  end

  test "saving a version whose instruments changed is refused", ctx do
    version = stored(ctx.scope, ctx.duet)
    oboe = %{ctx.flute | instrument: 68}

    assert {:error, changeset} =
             Library.save_version(ctx.scope, version, %{
               score: %{ctx.duet | parts: [oboe, ctx.piano]}
             })

    assert "The parts changed: save as a new version" in errors_on(changeset).score
  end

  test "renaming a part saves in place", ctx do
    version = stored(ctx.scope, ctx.duet)
    renamed = %{ctx.flute | name: "Flauto"}

    assert {:ok, saved} =
             Library.save_version(ctx.scope, version, %{
               score: %{ctx.duet | parts: [renamed, ctx.piano]}
             })

    assert saved.id == version.id
    assert hd(saved.score.parts).name == "Flauto"
  end

  test "a new version goes in its parts' arrangement", ctx do
    version = stored(ctx.scope, ctx.duet)
    solo = %{Score.new() | parts: [ctx.flute]}

    {:ok, saved} = Library.save_new_version(ctx.scope, version.key, version_attrs(%{score: solo}))

    assert saved.arrangement.signature == Part.signature([ctx.flute])
    assert saved.instrument == 73
    assert saved.number == 1
  end

  test "parts_changed? compares instruments and layouts, not names, and not on the draft", ctx do
    version = stored(ctx.scope, ctx.duet)
    renamed = %{ctx.duet | parts: [%{ctx.flute | name: "Flauto"}, ctx.piano]}
    re_laid = %{ctx.duet | parts: [ctx.flute, %{ctx.piano | layout: :treble}]}

    refute Library.parts_changed?(version, renamed)
    assert Library.parts_changed?(version, re_laid)
    refute Library.parts_changed?(%Version{score: Score.new()}, re_laid)
  end

  test "a version read is played on its first part's instrument, whatever was stored", ctx do
    version = version_fixture(ctx.scope, version: %{score: ctx.duet})
    # Stored before the instrument followed the parts.
    Repo.query!("UPDATE composition_versions SET instrument = 0 WHERE id = $1", [
      Ecto.UUID.dump!(version.id)
    ])

    assert Library.get_version!(ctx.scope, version.id).instrument == 73
  end

  defp stored(scope, score) do
    scope
    |> version_fixture(version: %{score: score})
    |> Repo.preload(key: :composition)
  end
end
