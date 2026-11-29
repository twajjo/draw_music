defmodule DrawMusic.Repo.Migrations.CreateCompositionArrangements do
  use Ecto.Migration

  # Composition → Key → Arrangement → Version (plans/parts-arrangements.md).
  # Every existing version gets the arrangement of its key and instrument:
  # one part, that instrument on a grand staff, named after it. Version
  # numbers are kept.
  def up do
    create table(:composition_arrangements) do
      add :key_id, references(:composition_keys, on_delete: :delete_all), null: false

      add :parts, :map, null: false
      add :signature, :string, null: false

      timestamps(type: :utc_datetime)
    end

    create unique_index(:composition_arrangements, [:key_id, :signature])

    alter table(:composition_versions) do
      add :arrangement_id, references(:composition_arrangements, on_delete: :delete_all)
    end

    flush()

    for [key_id, instrument] <-
          repo().query!("SELECT DISTINCT key_id, instrument FROM composition_versions").rows do
      arrangement_id = Ecto.UUID.generate()
      key_uuid = Ecto.UUID.cast!(key_id)

      part = %{
        "id" => Ecto.UUID.generate(),
        "name" => DrawMusic.Samples.instrument!(instrument).name,
        "short_name" => nil,
        "instrument" => instrument,
        "layout" => "grand"
      }

      repo().query!(
        """
        INSERT INTO composition_arrangements (id, key_id, parts, signature, inserted_at, updated_at)
        VALUES ($1, $2, $3, $4, now(), now())
        """,
        [
          Ecto.UUID.dump!(arrangement_id),
          Ecto.UUID.dump!(key_uuid),
          [part],
          "#{instrument}:grand"
        ]
      )

      repo().query!(
        "UPDATE composition_versions SET arrangement_id = $1 WHERE key_id = $2 AND instrument = $3",
        [Ecto.UUID.dump!(arrangement_id), Ecto.UUID.dump!(key_uuid), instrument]
      )
    end

    execute "ALTER TABLE composition_versions ALTER COLUMN arrangement_id SET NOT NULL"

    create index(:composition_versions, [:arrangement_id])
  end

  def down do
    alter table(:composition_versions) do
      remove :arrangement_id
    end

    drop table(:composition_arrangements)
  end
end
