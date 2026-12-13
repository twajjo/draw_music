defmodule DrawMusicWeb.Editor.RecordingSettings do
  @moduledoc """
  The MIDI capture menu's Recording settings, for this session: whether the
  click sounds, how many bars it counts in, and the grid played notes round
  to. Markup only: each choice sends `set_record` to `:target`
  (`DrawMusicWeb.Editor.MidiMenu`), with a `field` (`click`, `count_in` or
  `grid`) and its `value`.
  Nothing can change while a take records.
  """

  use Phoenix.Component

  @clicks [{"on", "On", "Click on every beat"}, {"off", "Off", "Keep time without a sound"}]
  @count_ins for bars <- 0..2, do: {to_string(bars), to_string(bars), "Bars of clicks first"}
  @grids [
    {"quarter", "1/4", "Notes round to the nearest quarter"},
    {"eighth", "1/8", "Notes round to the nearest eighth"},
    {"sixteenth", "1/16", "Notes round to the nearest sixteenth"}
  ]

  attr :id, :string, required: true, doc: "the menu's id; each choice's id is built from it"
  attr :click?, :boolean, required: true
  attr :count_in, :integer, required: true
  attr :grid, :atom, required: true
  attr :disabled?, :boolean, required: true
  attr :target, :any, required: true

  @doc "The three choices, under a heading."
  @spec recording_settings(map()) :: Phoenix.LiveView.Rendered.t()
  def recording_settings(assigns) do
    assigns = assign(assigns, clicks: @clicks, count_ins: @count_ins, grids: @grids)

    ~H"""
    <div id={"#{@id}-record"} class="space-y-2 border-t border-base-300 pt-3">
      <p class="text-sm font-medium">Recording, for now</p>
      <.choice
        id={"#{@id}-record-click"}
        label="Click"
        field="click"
        choices={@clicks}
        chosen={if(@click?, do: "on", else: "off")}
        disabled?={@disabled?}
        target={@target}
      />
      <.choice
        id={"#{@id}-record-count-in"}
        label="Count-in bars"
        field="count_in"
        choices={@count_ins}
        chosen={to_string(@count_in)}
        disabled?={@disabled?}
        target={@target}
      />
      <.choice
        id={"#{@id}-record-grid"}
        label="Round to"
        field="grid"
        choices={@grids}
        chosen={to_string(@grid)}
        disabled?={@disabled?}
        target={@target}
      />
    </div>
    """
  end

  attr :id, :string, required: true
  attr :label, :string, required: true
  attr :field, :string, required: true
  attr :choices, :list, required: true, doc: "`{value, label, hint}` for each button"
  attr :chosen, :string, required: true
  attr :disabled?, :boolean, required: true
  attr :target, :any, required: true
  # One setting: a label, and a row of buttons, one of them chosen.
  defp choice(assigns) do
    ~H"""
    <div class="flex items-center justify-between gap-2">
      <span class="text-sm opacity-70">{@label}</span>
      <div id={@id} class="join" role="radiogroup" aria-label={@label}>
        <button
          :for={{value, label, hint} <- @choices}
          id={"#{@id}-#{String.replace(value, "_", "-")}"}
          type="button"
          title={hint}
          role="radio"
          aria-checked={to_string(@chosen == value)}
          disabled={@disabled?}
          phx-click="set_record"
          phx-value-field={@field}
          phx-value-value={value}
          phx-target={@target}
          class={[
            "join-item btn btn-xs min-w-9",
            if(@chosen == value, do: "btn-primary", else: "btn-ghost")
          ]}
        >
          {label}
        </button>
      </div>
    </div>
    """
  end
end
