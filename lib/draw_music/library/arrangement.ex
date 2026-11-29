defmodule DrawMusic.Library.Arrangement do
  @moduledoc """
  What a key of a composition is scored for: its parts
  (`DrawMusic.Music.Part`), in score order, e.g. flute and piano. Within a
  key, arrangements are told apart by their instrumentation (`signature`:
  the instruments and staff layouts, names left out), so the same
  instruments under other names are the same arrangement.

  Composition → Key → Arrangement → Version (see
  `plans/parts-arrangements.md`). Versions are still numbered within their
  key; numbering per arrangement follows.
  """

  use Ecto.Schema
  import Ecto.Changeset

  alias DrawMusic.Library.{Key, Version}
  alias DrawMusic.Music.Part

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id
  schema "composition_arrangements" do
    field :signature, :string
    embeds_many :parts, Part, on_replace: :delete

    belongs_to :key, Key
    has_many :versions, Version, preload_order: [asc: :number]

    timestamps(type: :utc_datetime)
  end

  @type t() :: %__MODULE__{
          id: Ecto.UUID.t() | nil,
          signature: String.t() | nil,
          parts: [Part.t()],
          key_id: Ecto.UUID.t() | nil,
          key: Key.t() | Ecto.Association.NotLoaded.t(),
          versions: [Version.t()] | Ecto.Association.NotLoaded.t(),
          inserted_at: DateTime.t() | nil,
          updated_at: DateTime.t() | nil
        }

  @doc """
  Changeset for the parts (at least one); the signature follows them.
  `key_id` is set by `DrawMusic.Library`.
  """
  @spec changeset(t(), map()) :: Ecto.Changeset.t()
  def changeset(arrangement, attrs) do
    arrangement
    |> cast(attrs, [])
    |> cast_embed(:parts, required: true)
    |> put_signature()
    |> unique_constraint([:key_id, :signature],
      name: :composition_arrangements_key_id_signature_index
    )
  end

  defp put_signature(changeset) do
    parts = get_field(changeset, :parts)
    if parts == [], do: changeset, else: put_change(changeset, :signature, Part.signature(parts))
  end
end
