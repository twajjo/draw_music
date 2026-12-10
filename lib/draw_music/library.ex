defmodule DrawMusic.Library do
  @moduledoc """
  The Library context: a user's compositions, the keys each is kept in, the
  arrangements (instrumentations) within each key, and the numbered
  versions of each arrangement.

      Composition ─┬─ Key (G major) ─┬─ Arrangement (piano) ─┬─ Version 1
                   │                 │                       └─ Version 2
                   │                 └─ Arrangement (flute) ─── Version 1
                   └─ Key (D major) ─── Arrangement (piano) ─── Version 1

  Every function takes the caller's `%Scope{}`; records are only ever read or
  written for `scope.user`. Functions that produce a version return it with
  `key`, `key.composition` and `arrangement` loaded, and a version's score
  always has its parts (`Version.with_parts/1`).
  """

  import Ecto.Changeset, only: [add_error: 3, get_field: 2]
  import Ecto.Query, warn: false

  alias DrawMusic.Accounts.Scope
  alias DrawMusic.Library.{Arrangement, Arrangements, Composition, Import, Key, Version}
  alias DrawMusic.Music.{Part, Score}
  alias DrawMusic.Repo

  @doc """
  Returns a changeset for tracking composition changes in forms.
  """
  @spec change_composition(Scope.t(), Composition.t()) :: Ecto.Changeset.t()
  @spec change_composition(Scope.t(), Composition.t(), map()) :: Ecto.Changeset.t()
  def change_composition(%Scope{} = scope, %Composition{} = composition, attrs \\ %{}) do
    Composition.changeset(composition, attrs, scope)
  end

  @doc """
  Returns a changeset for tracking version changes in forms.
  """
  @spec change_version(Version.t()) :: Ecto.Changeset.t()
  @spec change_version(Version.t(), map()) :: Ecto.Changeset.t()
  def change_version(%Version{} = version, attrs \\ %{}), do: Version.changeset(version, attrs)

  @doc """
  Creates a composition (`composition_attrs`: name and credits) with one key
  (`key_attrs`: `sf`, `mode`) holding version 1 (`version_attrs`).
  """
  @spec create_composition(Scope.t(), map(), map(), map()) ::
          {:ok, Version.t()} | {:error, Ecto.Changeset.t()}
  def create_composition(%Scope{} = scope, composition_attrs, key_attrs, version_attrs) do
    Repo.transact(fn ->
      with {:ok, composition} <-
             %Composition{}
             |> Composition.changeset(composition_attrs, scope)
             |> Repo.insert(),
           {:ok, key} <- get_or_create_key(composition, key_attrs) do
        insert_version(key, version_parts(version_attrs), version_attrs)
      end
    end)
  end

  @doc """
  Deletes a composition with all of its keys and versions.
  """
  @spec delete_composition(Scope.t(), Composition.t()) ::
          {:ok, Composition.t()} | {:error, Ecto.Changeset.t()}
  def delete_composition(%Scope{} = scope, %Composition{} = composition) do
    true = owner?(scope, composition)
    Repo.delete(composition)
  end

  @doc """
  Deletes a key and its versions. A composition's last key cannot be deleted;
  delete the composition instead.
  """
  @spec delete_key(Scope.t(), Key.t()) ::
          {:ok, Key.t()} | {:error, :last_key | Ecto.Changeset.t()}
  def delete_key(%Scope{} = scope, %Key{composition: %Composition{} = composition} = key) do
    true = owner?(scope, composition)

    Repo.transact(fn ->
      lock_composition!(composition.id)

      if key_count(composition.id) > 1 do
        Repo.delete(key)
      else
        {:error, :last_key}
      end
    end)
  end

  @doc """
  Deletes one version. If it is the only version in its arrangement, the
  arrangement goes too; if that was the key's only arrangement, so does
  the key, unless it is the composition's only key: the composition's last
  version cannot be deleted (`{:error, :last_version}`).
  """
  @spec delete_version(Scope.t(), Version.t()) ::
          {:ok, Version.t()} | {:error, :last_version | Ecto.Changeset.t()}
  def delete_version(%Scope{} = scope, %Version{key: %Key{composition: %Composition{}}} = version) do
    composition = version.key.composition
    true = owner?(scope, composition)

    Repo.transact(fn ->
      lock_composition!(composition.id)

      cond do
        version_count(version.arrangement_id) > 1 -> Repo.delete(version)
        arrangement_count(version.key_id) > 1 -> delete_arrangement_of(version)
        key_count(composition.id) > 1 -> delete_key_of(version)
        true -> {:error, :last_version}
      end
    end)
  end

  @doc """
  Gets one of the user's compositions with keys and version summaries
  preloaded. Raises `Ecto.NoResultsError` if it does not exist or belongs to
  someone else.
  """
  @spec get_composition!(Scope.t(), Ecto.UUID.t()) :: Composition.t()
  def get_composition!(%Scope{} = scope, id) do
    Composition
    |> where(user_id: ^scope.user.id, id: ^id)
    |> preload(^[keys: [versions: {version_summaries(), :arrangement}]])
    |> Repo.one!()
  end

  @doc """
  Finds the user's composition with `name`, ignoring case. Returns `nil` if none.
  """
  @spec get_composition_by_name(Scope.t(), String.t()) :: Composition.t() | nil
  def get_composition_by_name(%Scope{} = scope, name) when is_binary(name) do
    Repo.get_by(Composition, user_id: scope.user.id, name: String.trim(name))
  end

  @doc """
  Gets the highest-numbered version in one of the user's keys.
  """
  @spec get_latest_version!(Scope.t(), Ecto.UUID.t()) :: Version.t()
  def get_latest_version!(%Scope{} = scope, key_id) do
    scope
    |> owned_versions()
    |> where([v], v.key_id == ^key_id)
    |> order_by(desc: :number)
    |> limit(1)
    |> Repo.one!()
    |> Version.with_parts()
  end

  @doc """
  Gets one of the user's versions by id, with `key` and `key.composition`
  loaded. Raises `Ecto.NoResultsError` if not found.
  """
  @spec get_version!(Scope.t(), Ecto.UUID.t()) :: Version.t()
  def get_version!(%Scope{} = scope, id) do
    scope
    |> owned_versions()
    |> where([v], v.id == ^id)
    |> Repo.one!()
    |> Version.with_parts()
  end

  @doc """
  Gets version `number` of one of the user's compositions in the key
  `{sf, mode}` and the arrangement with `slug` (nil: the short address),
  with `key`, `key.composition` and `arrangement` loaded. A short address
  from before arrangements had their own numbers still finds a version in
  another arrangement when its number is the only one like it in the key.
  Raises `Ecto.NoResultsError` if not found.
  """
  @spec get_version_by_number!(
          Scope.t(),
          Ecto.UUID.t(),
          {-7..7, :major | :minor},
          String.t() | nil,
          pos_integer()
        ) :: Version.t()
  def get_version_by_number!(%Scope{} = scope, composition_id, {sf, mode}, slug, number) do
    in_key =
      scope
      |> owned_versions()
      |> where([v, k, c, _a], c.id == ^composition_id and k.sf == ^sf and k.mode == ^mode)
      |> where([v], v.number == ^number)

    version =
      case slug do
        nil -> in_key |> Repo.all() |> Arrangements.short_address_match!()
        slug -> Repo.one!(where(in_key, [_v, _k, _c, a], a.slug == ^slug))
      end

    Version.with_parts(version)
  end

  @doc """
  Stores an imported piece (a `DrawMusic.Library.Import`, e.g. from
  `DrawMusic.MidiCodec.import/2`) under `name`. The key comes from the
  file's key signature. A name collision is resolved by `resolution`:

    * `:new` - create a new composition; `{:error, :name_taken}` if the name exists
    * `:replace` - in the existing composition, delete every version under the
      import's key and store the import as that key's version 1 (other keys
      are untouched)
    * `:new_version` - add the import as the next version under its key in the
      existing composition, creating the key if needed

  `:replace` and `:new_version` return `{:error, :not_found}` when no
  composition has that name.
  """
  @spec import_score(Scope.t(), String.t(), Import.t(), :new | :replace | :new_version) ::
          {:ok, Version.t()} | {:error, :name_taken | :not_found | Ecto.Changeset.t()}
  def import_score(scope, name, import, resolution)

  def import_score(%Scope{} = scope, name, %Import{} = import, :new) do
    case get_composition_by_name(scope, name) do
      nil ->
        composition_attrs = Map.put(import.composition, :name, name)
        create_composition(scope, composition_attrs, import.key, import.version)

      %Composition{} ->
        {:error, :name_taken}
    end
  end

  def import_score(%Scope{} = scope, name, import, :replace) do
    with {:ok, composition} <- fetch_by_name(scope, name) do
      Repo.transact(fn -> replace_key_versions(composition, import) end)
    end
  end

  def import_score(%Scope{} = scope, name, import, :new_version) do
    with {:ok, composition} <- fetch_by_name(scope, name) do
      parts = version_parts(import.version)
      save_in_arrangement(scope, composition, import.key, parts, import.version)
    end
  end

  @doc """
  Lists the user's compositions by name, with keys and version summaries
  (no scores) preloaded.
  """
  @spec list_compositions(Scope.t()) :: [Composition.t()]
  def list_compositions(%Scope{} = scope) do
    Composition
    |> where(user_id: ^scope.user.id)
    |> order_by(asc: :name)
    |> preload(^[keys: [versions: {version_summaries(), :arrangement}]])
    |> Repo.all()
  end

  @doc """
  Whether `score`'s parts are scored for something else than the stored
  `version`: other instruments or layouts, in order (`Part.signature/1`;
  names aside). Never on the draft, which isn't stored yet.
  """
  @spec parts_changed?(Version.t(), Score.t()) :: boolean()
  def parts_changed?(%Version{id: nil}, _score), do: false

  def parts_changed?(%Version{score: stored, instrument: instrument}, %Score{} = score) do
    signature(stored, instrument) != signature(score, instrument)
  end

  @doc """
  Save as new composition: same as `create_composition/4`.
  """
  @spec save_as_new_composition(Scope.t(), map(), map(), map()) ::
          {:ok, Version.t()} | {:error, Ecto.Changeset.t()}
  def save_as_new_composition(%Scope{} = scope, composition_attrs, key_attrs, version_attrs) do
    create_composition(scope, composition_attrs, key_attrs, version_attrs)
  end

  @doc """
  Stores `version_attrs` as the next version of the arrangement of `parts`
  under `key_attrs` (`sf`, `mode`) in an existing composition, making the
  key and the arrangement when the composition has neither yet. Used when
  a saved version goes into another key, and for an import added as a new
  version.
  """
  @spec save_in_arrangement(Scope.t(), Composition.t(), map(), [Part.t()], map()) ::
          {:ok, Version.t()} | {:error, Ecto.Changeset.t()}
  def save_in_arrangement(
        %Scope{} = scope,
        %Composition{} = composition,
        key_attrs,
        parts,
        version_attrs
      ) do
    true = owner?(scope, composition)

    Repo.transact(fn ->
      locked = lock_composition!(composition.id)

      with {:ok, key} <- get_or_create_key(locked, key_attrs) do
        insert_version(key, parts, version_attrs)
      end
    end)
  end

  @doc """
  Save as new version: stores `attrs` under the next number in its arrangement.
  """
  @spec save_new_version(Scope.t(), Key.t(), map()) ::
          {:ok, Version.t()} | {:error, Ecto.Changeset.t()}
  def save_new_version(
        %Scope{} = scope,
        %Key{composition: %Composition{} = composition} = key,
        attrs
      ) do
    true = owner?(scope, composition)

    Repo.transact(fn ->
      lock_composition!(composition.id)
      insert_version(key, version_parts(attrs), attrs)
    end)
  end

  @doc """
  Save: overwrites an existing version's content.
  """
  @spec save_version(Scope.t(), Version.t(), map()) ::
          {:ok, Version.t()} | {:error, Ecto.Changeset.t()}
  def save_version(
        %Scope{} = scope,
        %Version{key: %Key{composition: %Composition{}}} = version,
        attrs
      ) do
    true = owner?(scope, version.key.composition)

    with {:ok, saved} <-
           version |> Version.changeset(attrs) |> keep_parts(version) |> Repo.update() do
      {:ok, Repo.preload(saved, :arrangement)}
    end
  end

  @doc """
  Updates a composition's name, credits and notes.
  """
  @spec update_composition(Scope.t(), Composition.t(), map()) ::
          {:ok, Composition.t()} | {:error, Ecto.Changeset.t()}
  def update_composition(%Scope{} = scope, %Composition{} = composition, attrs) do
    true = owner?(scope, composition)

    composition
    |> Composition.changeset(attrs, scope)
    |> Repo.update()
  end

  defp arrangement_count(key_id) do
    Arrangement
    |> where(key_id: ^key_id)
    |> Repo.aggregate(:count)
  end

  # Its versions go with it (the foreign key deletes them).
  defp delete_arrangement_of(%Version{} = version) do
    Arrangement
    |> where(id: ^version.arrangement_id)
    |> Repo.delete_all()

    {:ok, version}
  end

  defp delete_key_of(%Version{} = version) do
    with {:ok, _key} <- Repo.delete(version.key), do: {:ok, version}
  end

  defp fetch_by_name(scope, name) do
    case get_composition_by_name(scope, name) do
      nil -> {:error, :not_found}
      composition -> {:ok, composition}
    end
  end

  # Callers hold the composition lock (or just inserted the composition).
  defp get_or_create_key(%Composition{} = composition, key_attrs) do
    changeset = Key.changeset(%Key{composition_id: composition.id}, key_attrs)

    existing =
      changeset.valid? &&
        Repo.get_by(Key,
          composition_id: composition.id,
          sf: Ecto.Changeset.get_field(changeset, :sf),
          mode: Ecto.Changeset.get_field(changeset, :mode)
        )

    case existing do
      %Key{} = key -> {:ok, %{key | composition: composition}}
      _ -> with {:ok, key} <- Repo.insert(changeset), do: {:ok, %{key | composition: composition}}
    end
  end

  # A version goes into its key's arrangement of `parts`, made if the key
  # has none yet, as its next number.
  defp insert_version(%Key{} = key, parts, attrs) do
    with {:ok, arrangement} <- Arrangements.find_or_create(key.id, parts),
         {:ok, version} <-
           %Version{
             key_id: key.id,
             arrangement_id: arrangement.id,
             number: Arrangements.next_number(arrangement.id)
           }
           |> Version.changeset(attrs)
           |> Repo.insert() do
      {:ok, %{version | key: key, arrangement: arrangement}}
    end
  end

  # A version's parts are fixed once saved: other instruments or layouts
  # are a new version.
  defp keep_parts(changeset, %Version{} = version) do
    case get_field(changeset, :score) do
      %Score{} = score -> refuse_if_changed(changeset, parts_changed?(version, score))
      _invalid -> changeset
    end
  end

  defp key_count(composition_id) do
    Key
    |> where(composition_id: ^composition_id)
    |> Repo.aggregate(:count)
  end

  defp lock_composition!(id) do
    Composition
    |> where(id: ^id)
    |> lock("FOR UPDATE")
    |> Repo.one!()
  end

  defp owned_versions(%Scope{} = scope) do
    Version
    |> join(:inner, [v], k in assoc(v, :key))
    |> join(:inner, [_v, k], c in assoc(k, :composition))
    |> join(:inner, [v], a in assoc(v, :arrangement))
    |> where([_v, _k, c], c.user_id == ^scope.user.id)
    |> preload([_v, k, c, a], key: {k, composition: c}, arrangement: a)
  end

  defp owner?(%Scope{user: user}, %Composition{user_id: user_id}), do: user.id == user_id

  defp refuse_if_changed(changeset, false = _parts_changed?), do: changeset

  defp refuse_if_changed(changeset, true = _parts_changed?) do
    add_error(changeset, :score, "The parts changed: save as a new version")
  end

  defp replace_key_versions(%Composition{} = composition, import) do
    locked = lock_composition!(composition.id)

    with {:ok, key} <- get_or_create_key(locked, import.key) do
      Repo.delete_all(where(Version, key_id: ^key.id))
      insert_version(key, version_parts(import.version), import.version)
    end
  end

  # What `score`'s parts are scored for (a score saved before parts has
  # one grand part on `instrument`).
  defp signature(%Score{} = score, instrument) do
    Part.signature(Score.with_parts(score, instrument).parts)
  end

  defp version_count(arrangement_id) do
    Version
    |> where(arrangement_id: ^arrangement_id)
    |> Repo.aggregate(:count)
  end

  # The parts a version made from `version_attrs` is scored for: its
  # score's (`Version.changeset/2` gives a score without parts its one).
  defp version_parts(version_attrs) do
    case get_field(Version.changeset(%Version{}, version_attrs), :score) do
      %Score{parts: [_first | _others] = parts} -> parts
      _invalid -> [Part.grand(0)]
    end
  end

  defp version_summaries do
    from v in Version,
      order_by: v.number,
      select:
        struct(v, [
          :id,
          :number,
          :key_id,
          :arrangement_id,
          :label,
          :time_num,
          :time_den,
          :time_symbol,
          :tempo_bpm,
          :inserted_at,
          :updated_at
        ])
  end
end
