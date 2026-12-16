defmodule DrawMusic.Music.Part do
  @moduledoc """
  One instrument line of a version (see `plans/parts-arrangements.md`): its
  name (and a short name for later lines of music; none means the name), a
  General MIDI instrument, and the staves it is written on (`layout`).

  A version's parts, in score order, make its arrangement
  (`DrawMusic.Library.Arrangement`); the instruments and layouts, without
  the names, are what tell arrangements apart (`signature/1`).
  """

  use Ecto.Schema
  import Ecto.Changeset

  alias DrawMusic.Music.Instruments
  alias DrawMusic.Samples

  # The kinds of staff a part can be written on; a layout is one of them,
  # or the grand staff (a treble and a bass staff braced).
  @staff_kinds [:treble, :bass, :treble_8vb, :alto, :tenor, :percussion]
  @layouts [:grand | @staff_kinds]
  @max_program 127
  @max_name_length 60

  @primary_key {:id, :binary_id, autogenerate: true}
  embedded_schema do
    field :name, :string
    field :short_name, :string
    field :instrument, :integer
    field :layout, Ecto.Enum, values: @layouts
  end

  @type staff_kind() :: :treble | :bass | :treble_8vb | :alto | :tenor | :percussion
  @type layout() :: :grand | staff_kind()
  @type t() :: %__MODULE__{
          id: Ecto.UUID.t() | nil,
          name: String.t() | nil,
          short_name: String.t() | nil,
          instrument: 0..127 | nil,
          layout: layout() | nil
        }

  @doc "Changeset for a part's name, short name, instrument and layout."
  @spec changeset(t(), map()) :: Ecto.Changeset.t()
  def changeset(part, attrs) do
    part
    |> cast(attrs, [:id, :name, :short_name, :instrument, :layout])
    |> validate_required([:name, :instrument, :layout])
    |> validate_length(:name, max: @max_name_length)
    |> validate_length(:short_name, max: @max_name_length)
    |> validate_number(:instrument,
      greater_than_or_equal_to: 0,
      less_than_or_equal_to: @max_program
    )
  end

  @doc """
  The one part a score has unless given others: the instrument on a grand
  staff, named after it.
  """
  @spec grand(0..127) :: t()
  def grand(instrument) when instrument in 0..@max_program do
    %__MODULE__{
      id: Ecto.UUID.generate(),
      name: Samples.instrument!(instrument).name,
      instrument: instrument,
      layout: :grand
    }
  end

  @doc "The most characters a part's name (or short name) may have."
  @spec max_name_length() :: pos_integer()
  def max_name_length, do: @max_name_length

  @doc "The staff layouts a part can have."
  @spec layouts() :: [layout()]
  def layouts, do: @layouts

  @doc """
  A new part on `instrument`: named after it, with its short name and the
  staff layout it is usually written on (`DrawMusic.Music.Instruments`).
  """
  @spec new(0..127) :: t()
  def new(instrument) when instrument in 0..@max_program do
    profile = Instruments.profile(instrument)

    %__MODULE__{
      id: Ecto.UUID.generate(),
      name: Samples.instrument!(instrument).name,
      short_name: profile.short_name,
      instrument: instrument,
      layout: profile.layout
    }
  end

  @doc """
  What sets an arrangement apart: each part's instrument and layout, in
  order (names left out), e.g. `"73:treble|0:grand"`.
  """
  @spec signature([t()]) :: String.t()
  def signature(parts) do
    Enum.map_join(parts, "|", fn %__MODULE__{instrument: instrument, layout: layout} ->
      "#{instrument}:#{layout}"
    end)
  end

  @doc "The kinds of staff a note or rest can be on."
  @spec staff_kinds() :: [staff_kind()]
  def staff_kinds, do: @staff_kinds

  @doc """
  The staves a part is written on, top to bottom: a grand staff's treble
  and bass, or the one staff of any other layout (named after it).
  """
  @spec staves(t() | layout()) :: [staff_kind()]
  def staves(%__MODULE__{layout: layout}), do: staves(layout)
  def staves(:grand), do: [:treble, :bass]
  def staves(layout) when layout in @staff_kinds, do: [layout]
end
