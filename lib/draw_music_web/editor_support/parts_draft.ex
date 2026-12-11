defmodule DrawMusicWeb.EditorSupport.PartsDraft do
  @moduledoc """
  The parts dialog's working list (`DrawMusicWeb.Editor.PartsDialog`): the
  parts as they will be applied, top to bottom. Nothing here touches the
  score; Apply hands the list to `DrawMusic.Music.Editing.apply_parts/3`.

    * Add appends a piano part (at most `Editing.Parts.max_parts/0`); a
      name already taken gets " 2", " 3".
    * A part moves up or down one place.
    * Removing a part is at once if it has no notes; one with notes asks
      first (`removing`). The last part stays.
    * A new instrument brings its name, short name and staff
      (`DrawMusic.Music.Instruments`), except those the user set.
  """

  alias DrawMusic.Music.Editing.Parts
  alias DrawMusic.Music.{Instruments, Part, Score}
  alias DrawMusic.Samples

  # The staves offered: every layout but percussion, which has no notes
  # yet that could be written on it.
  @offered_layouts Part.layouts() -- [:percussion]
  @layouts Map.new(@offered_layouts, &{Atom.to_string(&1), &1})
  # As `DrawMusic.Music.Part.changeset/2` allows.
  @max_name_length 60
  @piano 0
  @fields ~w(name short_name instrument layout)

  defstruct parts: [], sounding: MapSet.new(), edited: MapSet.new(), removing: nil

  @typedoc """
  The parts; the ids of those with notes (`sounding`); the fields the user
  set, as `{part_id, field}` (`edited`); the part waiting for its removal
  to be confirmed (`removing`).
  """
  @type t :: %__MODULE__{
          parts: [Part.t()],
          sounding: MapSet.t(Ecto.UUID.t()),
          edited: MapSet.t({Ecto.UUID.t(), String.t()}),
          removing: Ecto.UUID.t() | nil
        }

  @doc "Appends a piano part, unless the score has as many parts as it can."
  @spec add(t()) :: t()
  def add(%__MODULE__{parts: parts} = draft) do
    case length(parts) < Parts.max_parts() do
      true -> %{draft | parts: parts ++ [named(Part.new(@piano), parts)]}
      false -> draft
    end
  end

  @doc """
  The draft with one field of one part changed: `target` is the form's
  `_target` (`["parts", id, field]`), `params` its `"parts"` values.
  """
  @spec change(t(), term(), term()) :: t()
  def change(%__MODULE__{} = draft, params, ["parts", id, field])
      when is_map(params) and field in @fields do
    with %{^field => value} when is_binary(value) <- params[id],
         %Part{} = part <- Enum.find(draft.parts, &(&1.id == id)),
         {:ok, changed} <- put_field(draft, part, field, value) do
      %{
        draft
        | parts: Enum.map(draft.parts, &replaced(&1, changed)),
          edited: MapSet.put(draft.edited, {id, field})
      }
    else
      _unchanged -> draft
    end
  end

  def change(%__MODULE__{} = draft, _params, _target), do: draft

  @doc "Removes the part waiting for confirmation."
  @spec confirm_remove(t()) :: t()
  def confirm_remove(%__MODULE__{removing: nil} = draft), do: draft

  def confirm_remove(%__MODULE__{removing: id} = draft) do
    %{draft | parts: Enum.reject(draft.parts, &(&1.id == id)), removing: nil}
  end

  @doc "Keeps the part waiting for confirmation."
  @spec keep(t()) :: t()
  def keep(%__MODULE__{} = draft), do: %{draft | removing: nil}

  @doc "The staves a part can be written on, as select options."
  @spec layout_options() :: [{String.t(), String.t()}]
  def layout_options do
    for layout <- Part.layouts(),
        layout != :percussion,
        do: {layout_name(layout), to_string(layout)}
  end

  @doc "Moves the part `id` one place `:up` or `:down`, if there is room."
  @spec move(t(), Ecto.UUID.t(), :up | :down) :: t()
  def move(%__MODULE__{parts: parts} = draft, id, direction) do
    index = Enum.find_index(parts, &(&1.id == id))

    case neighbour(index, direction) do
      other when is_integer(other) and other in 0..(length(parts) - 1)//1 ->
        %{draft | parts: swap(parts, index, other)}

      _none ->
        draft
    end
  end

  @doc "A draft of `parts`; `sounding` are the ids of those that have notes."
  @spec new([Part.t()], Enumerable.t()) :: t()
  def new(parts, sounding), do: %__MODULE__{parts: parts, sounding: MapSet.new(sounding)}

  @doc """
  Removes the part `id`: at once if it has no notes, else once confirmed
  (`confirm_remove/1`). The last part stays.
  """
  @spec remove(t(), Ecto.UUID.t()) :: t()
  def remove(%__MODULE__{parts: [_only]} = draft, _id), do: draft

  def remove(%__MODULE__{} = draft, id) do
    case MapSet.member?(draft.sounding, id) do
      true -> %{draft | removing: id}
      false -> %{draft | parts: Enum.reject(draft.parts, &(&1.id == id))}
    end
  end

  @doc "The ids of the score's parts that have notes."
  @spec sounding(Score.t()) :: MapSet.t(Ecto.UUID.t())
  def sounding(%Score{measures: measures}) do
    MapSet.new(for measure <- measures, note <- measure.notes, do: note.part_id)
  end

  # A new instrument brings its defaults for the fields the user didn't set.
  defp instrument_defaults(draft, part, program) do
    profile = Instruments.profile(program)
    others = Enum.reject(draft.parts, &(&1.id == part.id))

    defaults = [
      name: named(%{part | name: Samples.instrument!(program).name}, others).name,
      short_name: profile.short_name,
      layout: profile.layout
    ]

    for {field, value} <- defaults,
        not MapSet.member?(draft.edited, {part.id, Atom.to_string(field)}),
        reduce: %{part | instrument: program} do
      part -> Map.put(part, field, value)
    end
  end

  defp layout_name(:grand), do: "Grand staff"
  defp layout_name(:treble_8vb), do: "Treble 8vb"
  defp layout_name(layout), do: layout |> to_string() |> String.capitalize()

  # The part named so no other part among `others` has its name: " 2",
  # " 3" after a name already taken.
  defp named(%Part{name: name} = part, others) do
    taken = MapSet.new(others, & &1.name)

    case MapSet.member?(taken, name) do
      false ->
        part

      true ->
        number =
          Enum.find(Stream.iterate(2, &(&1 + 1)), &(not MapSet.member?(taken, "#{name} #{&1}")))

        %{part | name: "#{name} #{number}"}
    end
  end

  # The place above or below `index` (nil: the part isn't there).
  defp neighbour(nil, _direction), do: nil
  defp neighbour(index, :up), do: index - 1
  defp neighbour(index, :down), do: index + 1

  defp put_field(draft, part, "instrument", value) do
    case Integer.parse(value) do
      {program, ""} when program in 0..127 -> {:ok, instrument_defaults(draft, part, program)}
      _not_a_program -> :error
    end
  end

  defp put_field(_draft, part, "layout", value) do
    with {:ok, layout} <- Map.fetch(@layouts, value), do: {:ok, %{part | layout: layout}}
  end

  # A blank name means the instrument's, as a blank short name means the
  # name.
  defp put_field(_draft, part, "name", value) do
    case tidy(value) do
      "" -> {:ok, %{part | name: Samples.instrument!(part.instrument).name}}
      name -> {:ok, %{part | name: name}}
    end
  end

  defp put_field(_draft, part, "short_name", value) do
    case tidy(value) do
      "" -> {:ok, %{part | short_name: nil}}
      short_name -> {:ok, %{part | short_name: short_name}}
    end
  end

  # `part` in place of the part with its id.
  defp replaced(%Part{id: id}, %Part{id: id} = changed), do: changed
  defp replaced(other, _changed), do: other

  defp swap(parts, i, j) do
    parts
    |> List.replace_at(i, Enum.at(parts, j))
    |> List.replace_at(j, Enum.at(parts, i))
  end

  # A name as typed, without surrounding spaces, cut to the longest allowed.
  defp tidy(name), do: name |> String.trim() |> String.slice(0, @max_name_length)
end
