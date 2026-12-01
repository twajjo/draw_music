defmodule DrawMusicWeb.VersionPicker do
  @moduledoc """
  The editor header's menu of a composition's versions, in every key,
  marking the one shown. A key with several arrangements lists each under
  its name (`DrawMusicWeb.LibraryComponents.arrangement_groups/1`).
  """

  use Phoenix.Component

  import DrawMusicWeb.CoreComponents, only: [icon: 1]

  import DrawMusicWeb.LibraryComponents,
    only: [arrangement_groups: 1, version_entries: 1, version_path: 3]

  alias DrawMusic.Library.Key
  alias DrawMusicWeb.Dropdown

  @doc "The menu, its button naming the version shown."
  attr :id, :string, required: true
  attr :composition, :map, required: true
  attr :version, :map, required: true, doc: "the version being shown, with its key"
  @spec version_picker(map()) :: Phoenix.LiveView.Rendered.t()
  def version_picker(assigns) do
    ~H"""
    <Dropdown.dropdown id={@id} class="dropdown-end">
      <:summary class="btn btn-sm">
        {current_where(@composition, @version)} · v{@version.number}
        <.icon name="hero-chevron-down" class="size-4" />
      </:summary>
      <ul class="dropdown-content z-20 mt-1 w-64 rounded-box border border-base-300 bg-base-100 p-2 shadow-lg">
        <li :for={key <- @composition.keys} class="py-1">
          <p class="px-2 text-xs font-semibold uppercase opacity-60">{Key.name(key)}</p>
          <div :for={{name, versions} <- arrangement_groups(key)}>
            <p :if={name} class="px-2 pt-1 text-xs opacity-60">{name}</p>
            <.picker_link
              :for={version <- versions}
              id={"#{@id}-#{version.id}"}
              navigate={version_path(@composition.id, key, version)}
              version={version}
              current?={version.id == @version.id}
              nested?={name != nil}
            />
          </div>
        </li>
      </ul>
    </Dropdown.dropdown>
    """
  end

  # Where the shown version is kept, as `version_entries/1` names it.
  defp current_where(composition, version) do
    Enum.find_value(version_entries(composition), Key.name(version.key), fn {_key, where, entry} ->
      entry.id == version.id && where
    end)
  end

  # One version in the menu: its number and label, the current one marked.
  attr :id, :string, required: true
  attr :navigate, :string, required: true
  attr :version, :map, required: true
  attr :current?, :boolean, required: true
  attr :nested?, :boolean, required: true, doc: "under an arrangement's name"

  defp picker_link(assigns) do
    ~H"""
    <.link
      id={@id}
      navigate={@navigate}
      aria-current={if(@current?, do: "page")}
      class={[
        "block rounded px-2 py-1 text-sm transition-colors hover:bg-base-200",
        @nested? && "pl-4",
        @current? && "font-semibold text-primary"
      ]}
    >
      v{@version.number}<span :if={@version.label} class="opacity-60"> · {@version.label}</span>
    </.link>
    """
  end
end
