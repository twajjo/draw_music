# Unsaved work survives a reload

A reload, an accidental close-and-reopen, or the browser's Back and Forward
must not lose unsaved work. Today the main page always opens a new blank
draft, and a saved version always opens as saved, so any unsaved edits
are gone.

## Decisions (2026-11-25)

- **In memory, on the server:** an ETS table owned by a supervised
  process. A server restart (a deploy, restarting the dev server) loses the
  drafts, and that is accepted: it is not the user's doing. The user is
  protected from losing work through their own actions.
- **No database table:** nothing to clean up, and the library holds only
  what the user saved.
- **Not the browser session:** the cookie holds about 4 KB, and a LiveView
  can't write it after mount.
- **Key:** the user and the page: `{user_id, :new}` for the main page,
  `{user_id, {:version, version_id}}` for a saved version with unsaved edits.
- **Entry:** the editor's whole state: the `Session` (score, settings,
  selection, undo and redo), the version extras (instrument and the like),
  and the composition details shown in the header.
- **Lifetime:** written after every change that makes the editor dirty.
  Removed on save, on discard, and when nothing is left unsaved. An entry
  idle for a day is swept out.
- **Two tabs on one page:** the latest write wins.
- The "unsaved changes" warning before leaving stays as it is.

## PRs

1. **`DrawMusic.Drafts`, the store:** a GenServer owning the ETS table
   (writes go straight to ETS, so a long score isn't copied through the
   process), with `put/2`, `fetch/1` and `delete/1`, plus an hourly sweep
   of idle entries. Added to the application's supervision tree. Tests:
   put/fetch/delete, and the sweep.
2. **The editor keeps its draft:** `EditorLive` writes the draft after
   each change (edits, undo/redo, Score settings, details, instrument) and
   removes it on save or discard; on mount, it resumes a draft found
   under its key. Tests: change, remount (a reload), and the change is
   there; save, remount, and the draft is gone.
3. **Say so:** on resuming, a flash says unsaved changes were restored,
   with a way to discard them and start fresh. A cheat-sheet note (and a
   topic for the user guide).

## Status

- **PR 1, the store (done, #91):** `DrawMusic.Drafts` (`put/3`, `fetch/2`,
  `delete/2`, straight on the public ETS table) and
  `DrawMusic.Drafts.Store` (owns the table, sweeps hourly; `sweep/1` on
  demand), with `Drafts.StoreState`. Options and state keys carry their
  units (`max_idle_ms`, `sweep_every_ms`), from the review. Started in the application before
  the endpoint. A draft is any term for now; PR 2 gives it a struct.
- **PR 2, the editor keeps its draft (done, #92):**
  `DrawMusicWeb.EditorSupport.Draft` (session, extras, composition; `key/2`)
  and `DrawMusicWeb.EditorLive.KeepDraft`: `resume/1` on mount, an
  `:after_render` hook that keeps the draft while there is unsaved work
  (written only when it changed) and drops it once saved, and `forget/1`
  for a save that opens another page. On the main page, details given
  before the first save count as work. Undoing back to the saved score
  still counts as unsaved (`Session.dirty?` is a flag), so the draft stays
  until a save. Until PR 3, the only way to start the main page afresh is
  to save the draft.
- **PR 3, say so (in review):** `DrawMusicWeb.Editor.RestoredNotice`, a
  LiveComponent under the header while restored work is on the page:
  Discard (confirmed) sends `:discard_draft`, and the editor drops the
  draft (`KeepDraft.discard/1`, which keeps no more) and opens the address
  afresh; × hides it. Saving in place hides it too. A cheat-sheet entry
  under Saving. User guide topic: unsaved work and reloads.
