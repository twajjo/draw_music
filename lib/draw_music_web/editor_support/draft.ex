defmodule DrawMusicWeb.EditorSupport.Draft do
  @moduledoc """
  The editor's unsaved work, as kept across a reload in `DrawMusic.Drafts`
  (see `DrawMusicWeb.EditorLive.KeepDraft`): the session (score, settings,
  selection, undo and redo), the version's extras (tempo marking,
  instrument), and the composition (its name and details, which a new
  piece keeps until its first save).
  """

  alias DrawMusic.Drafts
  alias DrawMusic.Library.{Composition, Version}
  alias DrawMusic.Music.Session
  alias DrawMusicWeb.Editor.VersionExtras

  @enforce_keys [:session, :extras, :composition]
  defstruct [:session, :extras, :composition]

  @type t() :: %__MODULE__{
          session: Session.t(),
          extras: VersionExtras.t(),
          composition: Composition.t()
        }

  @doc """
  Where `user_id`'s draft of `version` is kept: the main page's new piece
  (a version not yet saved), or a saved version.
  """
  @spec key(pos_integer(), Version.t()) :: Drafts.key()
  def key(user_id, %Version{id: nil}), do: {user_id, :new}
  def key(user_id, %Version{id: id}), do: {user_id, {:version, id}}
end
