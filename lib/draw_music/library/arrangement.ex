defmodule DrawMusic.Library.Arrangement do
  @moduledoc """
  What a key of a composition is scored for: its parts
  (`DrawMusic.Music.Part`), in score order, e.g. flute and piano. Within a
  key, arrangements are told apart by their instrumentation (`signature`:
  the instruments and staff layouts, names left out), so the same
  instruments under other names are the same arrangement.

  Composition → Key → Arrangement → Version (see
  `plans/parts-arrangements.md`). Versions are numbered within their
  arrangement. Its `slug`, made from its parts' names when it is made
  (`slug_for/1`) and never changed, names it in addresses
  (`/c-major/flute-piano/v/1`); the one-part grand piano arrangement has
  none, keeping the short address (`/c-major/v/1`).
  """

  use Ecto.Schema
  import Ecto.Changeset

  alias DrawMusic.Library.{Key, Version}
  alias DrawMusic.Music.Part

  # A grand piano on its own: the arrangement most versions have.
  @short_address_signature "0:grand"

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id
  schema "composition_arrangements" do
    field :signature, :string
    field :slug, :string
    embeds_many :parts, Part, on_replace: :delete

    belongs_to :key, Key
    has_many :versions, Version, preload_order: [asc: :number]

    timestamps(type: :utc_datetime)
  end

  @type t() :: %__MODULE__{
          id: Ecto.UUID.t() | nil,
          signature: String.t() | nil,
          slug: String.t() | nil,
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

  @doc """
  The arrangement's name, from its parts' names in score order:
  "Flute", "Flute and Piano", "Flute, Oboe and Piano".
  """
  @spec name(t()) :: String.t()
  def name(%__MODULE__{parts: parts}), do: parts_name(parts)

  @doc """
  The name of an arrangement of `parts` (see `name/1`), for parts not yet
  saved in one, such as the editor's score.
  """
  @spec parts_name([Part.t()]) :: String.t()
  def parts_name(parts) do
    case Enum.map(parts, & &1.name) do
      [] -> ""
      [only] -> only
      names -> Enum.join(Enum.drop(names, -1), ", ") <> " and " <> List.last(names)
    end
  end

  @doc """
  The slug for an arrangement of `parts`: their names, lowercased and
  joined with hyphens; nil for the one-part grand piano arrangement, which
  keeps the short address.
  """
  @spec slug_for([Part.t()]) :: String.t() | nil
  def slug_for(parts) do
    case Part.signature(parts) do
      @short_address_signature -> nil
      _other -> parts |> Enum.map_join("-", & &1.name) |> slugify()
    end
  end

  defp put_signature(changeset) do
    parts = get_field(changeset, :parts)
    if parts == [], do: changeset, else: put_change(changeset, :signature, Part.signature(parts))
  end

  defp slugify(text) do
    text
    |> String.downcase()
    |> String.replace(~r/[^a-z0-9]+/u, "-")
    |> String.trim("-")
  end
end
