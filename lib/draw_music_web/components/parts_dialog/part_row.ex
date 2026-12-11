defmodule DrawMusicWeb.PartsDialog.PartRow do
  @moduledoc """
  One part in the parts dialog (`DrawMusicWeb.Editor.PartsDialog`): its
  name, short name, instrument and staff, the buttons that move or remove
  it, and the question asked before a part with notes is removed. The
  dialog handles its events (`phx-target`).
  """

  use Phoenix.Component

  import DrawMusicWeb.CoreComponents, only: [icon: 1, input: 1]

  alias DrawMusic.Music.Part

  attr :part, Part, required: true
  attr :first?, :boolean, required: true
  attr :last?, :boolean, required: true
  attr :only?, :boolean, required: true, doc: "whether it is the score's one part"
  attr :removing?, :boolean, required: true, doc: "whether its removal waits for a yes"
  attr :instrument_options, :list, required: true
  attr :layout_options, :list, required: true
  attr :target, :any, required: true

  @doc "A part's fields and buttons."
  @spec part_row(map()) :: Phoenix.LiveView.Rendered.t()
  def part_row(assigns) do
    ~H"""
    <li id={"part-#{@part.id}"} data-part={@part.id} class="rounded-box border border-base-300 p-3">
      <div class="grid items-end gap-2 sm:grid-cols-[1fr_7rem_14rem_10rem_auto]">
        <.text_field part={@part} field={:name} label="Name" />
        <.text_field part={@part} field={:short_name} label="Short name" placeholder={@part.name} />
        <.input
          id={"part-#{@part.id}-instrument"}
          name={"parts[#{@part.id}][instrument]"}
          type="select"
          label="Instrument"
          value={@part.instrument}
          options={@instrument_options}
        />
        <.input
          id={"part-#{@part.id}-layout"}
          name={"parts[#{@part.id}][layout]"}
          type="select"
          label="Staff"
          value={to_string(@part.layout)}
          options={@layout_options}
        />
        <.row_buttons part={@part} first?={@first?} last?={@last?} only?={@only?} target={@target} />
      </div>
      <.confirm_removal :if={@removing?} part={@part} target={@target} />
    </li>
    """
  end

  attr :part, Part, required: true
  attr :target, :any, required: true

  # Asked before a part with notes goes, with its notes.
  defp confirm_removal(assigns) do
    ~H"""
    <div
      id={"part-#{@part.id}-confirm"}
      role="alert"
      class="mt-2 flex items-center gap-2 rounded bg-warning/15 px-3 py-2 text-sm"
    >
      <span>Remove {@part.name} and its notes?</span>
      <button
        id={"part-#{@part.id}-confirm-remove"}
        type="button"
        phx-click="confirm_remove"
        phx-target={@target}
        class="btn btn-warning btn-xs ml-auto"
      >
        Remove
      </button>
      <button
        id={"part-#{@part.id}-keep"}
        type="button"
        phx-click="keep"
        phx-target={@target}
        class="btn btn-ghost btn-xs"
      >
        Keep
      </button>
    </div>
    """
  end

  attr :id, :string, required: true
  attr :title, :string, required: true
  attr :icon, :string, required: true
  attr :event, :string, required: true
  attr :disabled, :boolean, required: true
  attr :target, :any, required: true
  attr :rest, :global, include: ~w(phx-value-id phx-value-direction)

  # A small square button of the row.
  defp row_button(assigns) do
    ~H"""
    <button
      id={@id}
      type="button"
      title={@title}
      aria-label={@title}
      phx-click={@event}
      phx-target={@target}
      disabled={@disabled}
      class="btn btn-ghost btn-sm btn-square join-item"
      {@rest}
    >
      <.icon name={@icon} class="size-4" />
    </button>
    """
  end

  attr :part, Part, required: true
  attr :first?, :boolean, required: true
  attr :last?, :boolean, required: true
  attr :only?, :boolean, required: true
  attr :target, :any, required: true

  # Up, down and remove.
  defp row_buttons(assigns) do
    ~H"""
    <div class="join mb-2">
      <.row_button
        id={"part-#{@part.id}-up"}
        title="Move up"
        icon="hero-arrow-up-micro"
        event="move"
        disabled={@first?}
        target={@target}
        phx-value-id={@part.id}
        phx-value-direction="up"
      />
      <.row_button
        id={"part-#{@part.id}-down"}
        title="Move down"
        icon="hero-arrow-down-micro"
        event="move"
        disabled={@last?}
        target={@target}
        phx-value-id={@part.id}
        phx-value-direction="down"
      />
      <.row_button
        id={"part-#{@part.id}-remove"}
        title={if(@only?, do: "A score keeps at least one part", else: "Remove")}
        icon="hero-trash-micro"
        event="remove"
        disabled={@only?}
        target={@target}
        phx-value-id={@part.id}
      />
    </div>
    """
  end

  attr :part, Part, required: true
  attr :field, :atom, required: true
  attr :label, :string, required: true
  attr :placeholder, :string, default: nil

  # A part's name or short name.
  defp text_field(assigns) do
    ~H"""
    <.input
      id={"part-#{@part.id}-#{@field}"}
      name={"parts[#{@part.id}][#{@field}]"}
      type="text"
      label={@label}
      value={Map.get(@part, @field)}
      placeholder={@placeholder}
      maxlength="60"
      autocomplete="off"
    />
    """
  end
end
