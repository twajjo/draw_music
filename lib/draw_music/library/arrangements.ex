defmodule DrawMusic.Library.Arrangements do
  @moduledoc """
  How `DrawMusic.Library` files versions under arrangements: finding or
  making a key's arrangement for some parts, numbering versions within an
  arrangement, moving a version to another one, and reading a short
  address (one without an arrangement's slug).

  Not scoped: `DrawMusic.Library` checks ownership and holds the
  composition lock before calling in here.
  """

  import Ecto.Changeset, only: [put_change: 3]
  import Ecto.Query, only: [select: 3, where: 3]

  alias DrawMusic.Library.{Arrangement, Version}
  alias DrawMusic.Music.Part
  alias DrawMusic.Repo

  @doc """
  The key's arrangement of `parts`, found by their signature or made (with
  a slug no other arrangement of the key has).
  """
  @spec find_or_create(Ecto.UUID.t(), [Part.t()]) ::
          {:ok, Arrangement.t()} | {:error, Ecto.Changeset.t()}
  def find_or_create(key_id, parts) do
    case Repo.get_by(Arrangement, key_id: key_id, signature: Part.signature(parts)) do
      %Arrangement{} = arrangement ->
        {:ok, arrangement}

      nil ->
        %Arrangement{key_id: key_id, slug: free_slug(key_id, Arrangement.slug_for(parts))}
        |> Arrangement.changeset(%{parts: Enum.map(parts, &Map.from_struct/1)})
        |> Repo.insert()
    end
  end

  @doc """
  The changeset moving `version` to `arrangement`, under its next number,
  or left as it is when the version is already there.
  """
  @spec move_to(Ecto.Changeset.t(), Version.t(), Arrangement.t()) :: Ecto.Changeset.t()
  def move_to(changeset, %Version{arrangement_id: id}, %Arrangement{id: id}), do: changeset

  def move_to(changeset, %Version{}, %Arrangement{} = arrangement) do
    changeset
    |> put_change(:arrangement_id, arrangement.id)
    |> put_change(:number, next_number(arrangement.id))
  end

  @doc "The number the arrangement's next version gets."
  @spec next_number(Ecto.UUID.t()) :: pos_integer()
  def next_number(arrangement_id) do
    Version
    |> where([v], v.arrangement_id == ^arrangement_id)
    |> select([v], coalesce(max(v.number), 0))
    |> Repo.one()
    |> Kernel.+(1)
  end

  @doc """
  What a short address (no slug) names among a key's versions with its
  number, each with its arrangement loaded: the grand piano arrangement's,
  or else the only one there is. Two or more in other arrangements name
  none of them. Raises `Ecto.NoResultsError` when it names none.
  """
  @spec short_address_match!([Version.t()]) :: Version.t()
  def short_address_match!(versions) do
    case Enum.split_with(versions, &is_nil(&1.arrangement.slug)) do
      {[version], _others} -> version
      {[], [version]} -> version
      _none_or_ambiguous -> raise Ecto.NoResultsError, queryable: Version
    end
  end

  # `slug`, or with -2, -3, … when another arrangement of the key has it.
  defp free_slug(_key_id, nil), do: nil

  defp free_slug(key_id, slug) do
    taken =
      Arrangement
      |> where([a], a.key_id == ^key_id)
      |> select([a], a.slug)
      |> Repo.all()
      |> MapSet.new()

    Stream.iterate(1, &(&1 + 1))
    |> Stream.map(fn
      1 -> slug
      n -> "#{slug}-#{n}"
    end)
    |> Enum.find(&(&1 not in taken))
  end
end
