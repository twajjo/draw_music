defmodule DrawMusicWeb.LibraryComponents do
  @moduledoc """
  Pieces of the composition library: a composition's row with its keys and
  versions, and links to versions.
  """

  use DrawMusicWeb, :verified_routes
  use Phoenix.Component

  import DrawMusicWeb.CoreComponents, only: [icon: 1, input: 1]

  alias DrawMusic.Library.{Arrangement, Key, Version}
  alias DrawMusic.Music.{Context, TempoMarking}
  alias DrawMusic.Samples
  alias DrawMusicWeb.Dropdown
  alias DrawMusicWeb.EditorSupport.Settings

  @doc """
  A composition's details: its name, subtitle, credits and notes. They
  belong to the composition, so every key and version shares them.
  """
  attr :form, Phoenix.HTML.Form, required: true
  @spec composition_fields(map()) :: Phoenix.LiveView.Rendered.t()
  def composition_fields(assigns) do
    ~H"""
    <.input field={@form[:name]} label="Name" required phx-debounce="300" />
    <.input field={@form[:subtitle]} label="Subtitle" />
    <div class="grid gap-x-4 sm:grid-cols-2">
      <.input field={@form[:composer]} label="Composer" />
      <.input field={@form[:arranger]} label="Arranger" />
      <.input field={@form[:lyricist]} label="Lyricist" />
      <.input field={@form[:copyright]} label="Copyright" />
    </div>
    <.input field={@form[:notes]} type="textarea" label="Notes" rows="3" />
    """
  end

  @doc """
  A composition with its credits and versions: each version an Edit button
  (its key, its arrangement in a key that has several, and its number)
  beside a Delete button that asks first. Deleting a composition's only
  version deletes the composition.
  """
  attr :id, :string, required: true
  attr :composition, :map, required: true
  @spec composition_row(map()) :: Phoenix.LiveView.Rendered.t()
  def composition_row(assigns) do
    assigns =
      assigns
      |> assign(:only?, version_count(assigns.composition) == 1)
      |> assign(:entries, version_entries(assigns.composition))

    ~H"""
    <article
      id={@id}
      class="rounded-box border border-base-300 bg-base-100 p-4 shadow-sm transition-shadow hover:shadow-md"
    >
      <header class="flex flex-wrap items-center justify-between gap-2">
        <div class="flex flex-wrap items-baseline gap-x-3">
          <h2 class="text-lg font-semibold">{@composition.name}</h2>
          <p :if={credits(@composition) != ""} class="text-sm opacity-70">
            {credits(@composition)}
          </p>
        </div>
        <.details_button id={"details-#{@composition.id}"} phx-value-id={@composition.id} />
      </header>
      <ul class="mt-3 flex flex-wrap gap-2">
        <%= for {key, where, version} <- @entries do %>
          <li class="join">
            <.link
              id={"version-#{version.id}"}
              navigate={version_path(@composition.id, key, version)}
              class="btn btn-sm join-item gap-1.5"
              title={"Edit #{where}, version #{version.number}"}
            >
              <.icon name="hero-pencil-square" class="size-4" />
              {where} · v{version.number}
              <span :if={version.label} class="opacity-60">· {version.label}</span>
            </.link>
            <button
              id={"delete-version-#{version.id}"}
              type="button"
              phx-click="delete_version"
              phx-value-id={version.id}
              data-confirm={delete_question(@composition, where, version, @only?)}
              class="btn btn-sm btn-square join-item text-error transition-colors hover:bg-error hover:text-error-content"
              title={"Delete #{where}, version #{version.number}"}
              aria-label={"Delete #{where}, version #{version.number}"}
            >
              <.icon name="hero-trash" class="size-4" />
            </button>
          </li>
        <% end %>
      </ul>
    </article>
    """
  end

  @doc "The composition's credits on one line."
  @spec credits(DrawMusic.Library.Composition.t()) :: String.t()
  def credits(composition) do
    [composition.composer, composition.arranger && "arr. #{composition.arranger}"]
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.join(" · ")
  end

  @doc "The button that opens a composition's details (see `DrawMusicWeb.DetailsDialog`)."
  attr :id, :string, required: true
  attr :rest, :global
  @spec details_button(map()) :: Phoenix.LiveView.Rendered.t()
  def details_button(assigns) do
    ~H"""
    <button
      id={@id}
      type="button"
      phx-click="edit_details"
      class="btn btn-ghost btn-sm gap-1 transition-colors"
      title="Edit the name, credits and notes"
      {@rest}
    >
      <.icon name="hero-pencil-square" class="size-4" /> Details
    </button>
    """
  end

  @doc """
  The instrument picker's options: GM instruments grouped by family, with
  the ones not downloaded to this server marked "(not installed)" and drawn
  in the warning colour (yellow).
  """
  @spec instrument_options() :: [{String.t(), [{String.t(), 0..127} | keyword()]}]
  def instrument_options do
    installed = Samples.installed()

    for family <- Samples.families() do
      options =
        for %{family: ^family} = instrument <- Samples.instruments() do
          instrument_option(instrument, MapSet.member?(installed, instrument.program))
        end

      {family, options}
    end
  end

  @doc "Every key as select options, grouped into major and minor, valued by slug."
  @spec key_options() :: [{String.t(), [{String.t(), String.t()}]}]
  def key_options do
    for {label, mode} <- [{"Major", :major}, {"Minor", :minor}] do
      {label, for(sf <- -7..7, do: {Key.name(sf, mode), Key.slug(sf, mode)})}
    end
  end

  @doc """
  A score's settings inputs, a row per group of related settings, each
  labelled above its control: key, time signature and pickup; tempo
  marking and starting tempo; instrument. See `DrawMusicWeb.EditorSupport.Settings`.
  """
  attr :form, Phoenix.HTML.Form, required: true
  @spec score_settings_fields(map()) :: Phoenix.LiveView.Rendered.t()
  def score_settings_fields(assigns) do
    assigns =
      assign(assigns,
        key_options: key_options(),
        time_denominators: Context.time_denominators(),
        max_time_num: Context.max_time_num(),
        tempo_range: Context.tempo_range(),
        instrument_options: instrument_options()
      )

    ~H"""
    <%!-- What opens the staff: the key, the time signature and the pickup. --%>
    <.settings_row>
      <div class="w-36">
        <.input field={@form[:key]} type="select" label="Key" options={@key_options} />
      </div>
      <.time_numbers form={@form} max_time_num={@max_time_num} denominators={@time_denominators} />
      <.time_symbol form={@form} />
      <div class="w-28">
        <.input
          field={@form[:pickup_beats]}
          type="number"
          label="Pickup beats"
          min="0"
          max={Settings.pickup_max(@form.params)}
        />
      </div>
    </.settings_row>
    <.tempo_marking form={@form} tempo_range={@tempo_range} />
    <.settings_row>
      <div class="w-72">
        <.input
          id="settings-instrument"
          field={@form[:instrument]}
          type="select"
          label="Instrument"
          options={@instrument_options}
        />
      </div>
    </.settings_row>
    """
  end

  @doc """
  The tempo marking: which tempo, each shown with its words in every
  language that has one, and which of its words is printed over the first
  bar. Only the chosen marking's words can be printed (see
  `DrawMusicWeb.EditorSupport.Settings.follow_tempo_marking/1`). The starting
  tempo sits beside them, on the same row.
  """
  attr :form, Phoenix.HTML.Form, required: true
  attr :tempo_range, Range, required: true
  @spec tempo_marking(map()) :: Phoenix.LiveView.Rendered.t()
  def tempo_marking(assigns) do
    marking =
      TempoMarking.find(assigns.form[:tempo_marking].value) ||
        TempoMarking.find(TempoMarking.default())

    assigns = assign(assigns, :printed_options, printed_options(marking))

    ~H"""
    <.settings_row>
      <div class="w-full sm:w-72">
        <.input
          id="settings-tempo-marking"
          field={@form[:tempo_marking]}
          type="select"
          label="Tempo marking"
          options={tempo_marking_options()}
        />
      </div>
      <div class="w-52">
        <.input
          id="settings-tempo-text"
          field={@form[:tempo_text]}
          type="select"
          label="Printed in"
          options={@printed_options}
        />
      </div>
      <div class="w-40">
        <.input
          field={@form[:tempo_bpm]}
          type="number"
          label="Starting tempo (BPM)"
          min={@tempo_range.first}
          max={@tempo_range.last}
        />
      </div>
    </.settings_row>
    """
  end

  @doc "The tempo markings as select options, a group per section, valued by their key."
  @spec tempo_marking_options() :: [{String.t(), [{String.t(), String.t()}]}]
  def tempo_marking_options do
    for {title, markings} <- TempoMarking.sections() do
      {title,
       for(marking <- markings, do: {TempoMarking.label(marking), TempoMarking.key(marking)})}
    end
  end

  @doc """
  The time signature's numbers, under one label. Shown as common or cut
  time, they are fixed (4/4 or 2/2): the fields are locked, and hidden
  fields send the numbers, since a disabled field isn't submitted.
  """
  attr :form, Phoenix.HTML.Form, required: true
  attr :max_time_num, :integer, required: true
  attr :denominators, :list, required: true
  @spec time_numbers(map()) :: Phoenix.LiveView.Rendered.t()
  def time_numbers(assigns) do
    assigns = assign(assigns, :locked, locked_time(to_string(assigns.form[:time_symbol].value)))

    ~H"""
    <%!-- Each field brings its own fieldset spacing (core `input/1`), so this
         box adds none: the label and fields line up with the row's others. --%>
    <div>
      <span class="label">Time</span>
      <div class="flex items-end gap-2">
        <.input
          field={@form[:time_num]}
          type="number"
          min="1"
          max={@max_time_num}
          class="input w-16"
          aria-label="Beats per bar"
          disabled={@locked != nil}
        />
        <span class="pb-4 text-lg">/</span>
        <.input
          field={@form[:time_den]}
          type="select"
          options={@denominators}
          class="select w-20"
          aria-label="Beat value"
          disabled={@locked != nil}
        />
      </div>
      <%= if @locked do %>
        <input type="hidden" name={@form[:time_num].name} value={elem(@locked, 0)} />
        <input type="hidden" name={@form[:time_den].name} value={elem(@locked, 1)} />
      <% end %>
    </div>
    """
  end

  @doc """
  How the time signature is printed. Only 4/4 and 2/2 have a symbol
  (common and cut time), so only they get the choice; any other time is
  printed as numbers.
  """
  attr :form, Phoenix.HTML.Form, required: true
  @spec time_symbol(map()) :: Phoenix.LiveView.Rendered.t()
  def time_symbol(assigns) do
    time = {to_string(assigns.form[:time_num].value), to_string(assigns.form[:time_den].value)}
    assigns = assign(assigns, :symbol, symbol_option(time))

    ~H"""
    <div :if={@symbol} class="w-48">
      <.input
        field={@form[:time_symbol]}
        type="select"
        label="Shown as"
        options={[{"Numbers", "none"}, @symbol]}
      />
    </div>
    <input :if={!@symbol} type="hidden" name={@form[:time_symbol].name} value="none" />
    """
  end

  @doc """
  Path of a version's score view: `/compositions/:id/:key/v/:number`, with
  the arrangement's slug before `/v` when it has one (given the version,
  with its arrangement loaded). A bare number is the short address.
  """
  @spec version_path(Ecto.UUID.t(), Key.t(), Version.t() | pos_integer()) :: String.t()
  def version_path(composition_id, %Key{} = key, %Version{
        arrangement: %Arrangement{slug: slug},
        number: number
      })
      when is_binary(slug) do
    ~p"/compositions/#{composition_id}/#{Key.slug(key)}/#{slug}/v/#{number}"
  end

  def version_path(composition_id, %Key{} = key, %Version{number: number}) do
    version_path(composition_id, key, number)
  end

  def version_path(composition_id, %Key{} = key, number) when is_integer(number) do
    ~p"/compositions/#{composition_id}/#{Key.slug(key)}/v/#{number}"
  end

  @doc """
  A menu of all versions of a composition, in every key, marking the
  current one. A key with several arrangements lists each under its name.
  """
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

  # A key's versions by arrangement, each group with the arrangement's
  # name, or nil when the key has only the one arrangement.
  defp arrangement_groups(key) do
    case Key.by_arrangement(key) do
      [{_only, versions}] ->
        [{nil, versions}]

      groups ->
        Enum.map(groups, fn {arrangement, versions} ->
          {Arrangement.name(arrangement), versions}
        end)
    end
  end

  # Where the shown version is kept, as `version_entries/1` names it.
  defp current_where(composition, version) do
    Enum.find_value(version_entries(composition), Key.name(version.key), fn {_key, where, entry} ->
      entry.id == version.id && where
    end)
  end

  defp delete_question(composition, _where, _version, true = _only?) do
    "Delete #{composition.name}? This is its only version, so the composition goes too."
  end

  defp delete_question(composition, where, version, false) do
    "Delete #{composition.name}, #{where} version #{version.number}? This can't be undone."
  end

  defp instrument_option(instrument, true = _installed?),
    do: {instrument.name, instrument.program}

  defp instrument_option(instrument, false) do
    [
      key: "#{instrument.name} (not installed)",
      value: instrument.program,
      class: "text-warning"
    ]
  end

  # The numbers a time signature symbol stands for; none for "Numbers".
  defp locked_time("common"), do: {4, 4}
  defp locked_time("cut"), do: {2, 2}
  defp locked_time(_numbers), do: nil

  # One version in the picker: its number and label, the current one marked.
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

  # A marking's words as "Printed in" options, e.g. {"German: Schnell", "Schnell"}.
  defp printed_options(marking) do
    for {language, word} <- TempoMarking.words(marking) do
      {"#{TempoMarking.language_name(language)}: #{word}", word}
    end
  end

  # One row of related settings, each labelled above its control. A
  # control keeps its own width (a sized box around it), so a row wraps
  # only when the form is too narrow.
  slot :inner_block, required: true

  defp settings_row(assigns) do
    ~H"""
    <div class="col-span-full flex flex-wrap items-end gap-x-4">
      {render_slot(@inner_block)}
    </div>
    """
  end

  # The one time signature symbol a time can be printed as, if any.
  defp symbol_option({"4", "4"}), do: {"𝄴  Common time", "common"}
  defp symbol_option({"2", "2"}), do: {"𝄵  Cut time", "cut"}
  defp symbol_option(_time), do: nil

  defp version_count(composition) do
    Enum.reduce(composition.keys, 0, &(length(&1.versions) + &2))
  end

  # Every version as {key, where it is kept, version}: the key's name, and
  # in a key with several arrangements the arrangement's ("C major · Flute").
  defp version_entries(composition) do
    for key <- composition.keys,
        {name, versions} <- arrangement_groups(key),
        version <- versions do
      {key, where(key, name), version}
    end
  end

  defp where(key, nil = _arrangement_name), do: Key.name(key)
  defp where(key, arrangement_name), do: "#{Key.name(key)} · #{arrangement_name}"
end
