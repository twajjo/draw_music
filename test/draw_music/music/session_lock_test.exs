defmodule DrawMusic.Music.SessionLockTest do
  @moduledoc "The session's locked run of measures."
  use ExUnit.Case, async: true

  alias DrawMusic.Music.{Context, Editing, MeasureLock, Score, Session, Wall}

  setup do
    %{session: Session.new(Score.new(4), %Context{})}
  end

  test "measures are locked and unlocked by their locks, one run at a time",
       %{session: session} do
    {:ok, session} = Session.lock_measure(session, 1)
    {:ok, session} = Session.lock_measure(session, 2)
    assert MeasureLock.run(session.lock, session.score) == {1, 2}

    {:ok, three} = Session.lock_measure(session, 3)
    assert Session.lock_measure(three, 2) == {:error, :middle_of_run}

    assert Session.unlock_all(session).lock == nil
  end

  test "an edit starting in or before the run meets its wall; after it, none",
       %{session: session} do
    {:ok, session} = Session.lock_measure(session, 1)
    session = Session.set_lock_overflow(session, :drop)

    assert Session.wall_at(session, 4000) == %Wall{at_tick: 7680, overflow: :drop}
    assert Session.wall_at(session, 100) == %Wall{at_tick: 3840, overflow: :drop}
    assert Session.wall_at(session, 8000) == nil
  end

  test "the lock follows its measures through edits and undo", %{session: session} do
    {:ok, session} = Session.lock_measure(session, 1)
    {:ok, session, _extra} = Session.edit(session, &Editing.insert_measure(&1, &2, 0))
    assert MeasureLock.run(session.lock, session.score) == {2, 2}

    session = Session.undo(session)
    assert MeasureLock.run(session.lock, session.score) == {1, 1}
  end

  test "with nothing locked there is no wall, and the overflow choice waits",
       %{session: session} do
    assert Session.wall_at(session, 0) == nil
    assert Session.set_lock_overflow(session, :drop).lock == nil
  end
end
