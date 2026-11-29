defmodule DrawMusic.Repo.Migrations.AddMidiLengthToUsers do
  use Ecto.Migration

  # A preference: how long a note played on a MIDI keyboard is written,
  # the palette's picked value ("picked") or as long as the key is held
  # ("held").
  def change do
    alter table(:users) do
      add :midi_length, :string, null: false, default: "picked"
    end
  end
end
