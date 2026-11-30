# Recover: finish PR 2a (arrangement numbers and addresses)

## Context
The reboot interrupted PR 2a of `plans/parts-arrangements.md` ("numbers and
addresses"). PR 1 (#107) is merged to master. The jj working copy
(`upowlxqr`, on top of master, no description) holds the uncommitted 2a work,
and it looks complete:

- migration `20261129042104_number_versions_per_arrangement.exs`: adds
  `composition_arrangements.slug`, backfills it from part names, and moves the
  unique index from `(key_id, number)` to `(arrangement_id, number)`
- `Arrangement.slug/slug_for/1`; `Library`: `free_slug/2`, `insert_version/2`
  numbering per arrangement, `move_to/3` on instrument change,
  `get_version_by_number!/5` with a fallback for old short addresses
- `version_path/3` takes a version; router has the `/:key/:arrangement/v/:number`
  live and export routes; `VersionLookup` passes `params["arrangement"]`
- tests: `arrangements_test.exs` (numbering, slugs, lookup) and the new
  `editor_arrangement_address_test.exs`
- the plan doc's Status section is already updated

We don't know whether the migration ran or the tests passed before the reboot.

## Steps
1. **Verify the state:** `mix ecto.migrate` (dev) and then `mix test`, which
   migrates the test DB itself. If anything fails, fix it.
2. **Small fixes found when re-reading the diff:**
   - `get_version_by_number!/5`, nil slug: when an old short address matches
     versions in more than one arrangement, `Repo.one!(in_key)` raises
     `Ecto.MultipleResultsError`, which gives a 500. Make it raise
     `Ecto.NoResultsError` (a 404) instead: fetch with `Repo.all` and
     pattern-match `[version]`. Add a test for it.
   - `LibraryComponents.version_path/3`, second clause: a wrapped `do:` body
     breaks the house style (no `do:` form for wrapped bodies). Write it as a
     `do … end` block.
3. Run `mix precommit` and make it pass.
4. **Commit, push and open the PR** (13 files: one functional piece):
   - `jj describe -m "Arrangements number their own versions, with a slug in
     the address (parts and arrangements, PR 2a)"`; no Co-Authored-By trailer
   - `jj bookmark create arrangement-addresses -r @`, then `jj git push`
   - `gh pr create --base master`. The body summarises the decision (numbers
     per arrangement, a slug for every arrangement except the solo grand
     piano, old short addresses still work).
5. Mark PR 2a in `plans/parts-arrangements.md` with its PR number. Then ask
   the user whether the PR has been merged before starting 2b
   (`save_in_arrangement/5`, the delete rules, the list/picker grouped
   key → arrangement → versions).

## Verification
- `mix test test/draw_music/library/arrangements_test.exs test/draw_music_web/live/editor_arrangement_address_test.exs`,
  then the full `mix precommit`
- Manual check (the user runs the server): open a composition, save a new
  version with a flute. The address becomes `/c-major/flute/v/1` and the
  piano's v1 still opens at `/c-major/v/1`. SVG/MIDI export works from both.
