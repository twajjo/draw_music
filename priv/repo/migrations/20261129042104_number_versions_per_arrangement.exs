defmodule DrawMusic.Repo.Migrations.NumberVersionsPerArrangement do
  use Ecto.Migration

  # Versions are numbered within their arrangement, and an arrangement has a
  # slug for its addresses (/c-major/flute-piano/v/1), made from its parts'
  # names; a key's one-part grand piano arrangement has none, keeping the
  # short address (/c-major/v/1). Existing numbers were unique per key, so
  # they stay unique per arrangement.
  def up do
    alter table(:composition_arrangements) do
      add :slug, :string
    end

    create unique_index(:composition_arrangements, [:key_id, :slug])

    flush()

    for [id, signature, parts] <-
          repo().query!("SELECT id, signature, parts FROM composition_arrangements").rows,
        signature != "0:grand" do
      slug = parts |> Enum.map_join("-", & &1["name"]) |> slugify()
      repo().query!("UPDATE composition_arrangements SET slug = $1 WHERE id = $2", [slug, id])
    end

    drop unique_index(:composition_versions, [:key_id, :number])
    create unique_index(:composition_versions, [:arrangement_id, :number])
  end

  def down do
    drop unique_index(:composition_versions, [:arrangement_id, :number])
    create unique_index(:composition_versions, [:key_id, :number])
    drop unique_index(:composition_arrangements, [:key_id, :slug])

    alter table(:composition_arrangements) do
      remove :slug
    end
  end

  defp slugify(text) do
    text
    |> String.downcase()
    |> String.replace(~r/[^a-z0-9]+/u, "-")
    |> String.trim("-")
  end
end
