defmodule DrawMusic.Accounts.User do
  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id
  schema "users" do
    field :email, :string
    field :password, :string, virtual: true, redact: true
    field :hashed_password, :string, redact: true
    field :confirmed_at, :utc_datetime
    field :authenticated_at, :utc_datetime, virtual: true

    # Score display preferences, where an editor starts: one long staff or
    # page-style systems; black notation on white paper, or the ink on black
    # (nil: white). The UI theme is apart from them.
    field :score_layout, Ecto.Enum, values: [:strip, :page], default: :strip
    field :score_paper, Ecto.Enum, values: [:white, :black], default: :white
    field :score_ink_dark, :string
    # Reading aids: name the notes being placed, moved or selected (with
    # note_names_in_edit_only off, every note at all times); letter the
    # staff lines and spaces.
    field :show_note_names, :boolean, default: true
    field :note_names_in_edit_only, :boolean, default: true
    field :letter_staves, :boolean, default: false
    # Note entry from a MIDI keyboard: a note is as long as the palette's
    # picked value, or as long as its key is held.
    field :midi_length, Ecto.Enum, values: [:picked, :held], default: :picked

    timestamps(type: :utc_datetime)
  end

  @type t :: %__MODULE__{
          id: Ecto.UUID.t() | nil,
          email: String.t() | nil,
          password: String.t() | nil,
          hashed_password: String.t() | nil,
          confirmed_at: DateTime.t() | nil,
          authenticated_at: DateTime.t() | nil,
          score_layout: :strip | :page,
          score_paper: :white | :black,
          score_ink_dark: String.t() | nil,
          show_note_names: boolean(),
          note_names_in_edit_only: boolean(),
          letter_staves: boolean(),
          midi_length: :picked | :held,
          inserted_at: DateTime.t() | nil,
          updated_at: DateTime.t() | nil
        }

  @doc """
  A changeset for the user's preferences: the score's layout, paper and
  ink on black, and the reading aids. The ink on black must be a `#rrggbb` color
  readable on black: a WCAG contrast ratio of at least 7:1. Naming notes at
  all times (`note_names_in_edit_only` off) needs `show_note_names` on.
  """
  @spec preferences_changeset(t(), map()) :: Ecto.Changeset.t()
  def preferences_changeset(user, attrs) do
    user
    |> cast(attrs, [
      :score_layout,
      :score_paper,
      :score_ink_dark,
      :show_note_names,
      :note_names_in_edit_only,
      :letter_staves,
      :midi_length
    ])
    |> validate_required([
      :score_layout,
      :score_paper,
      :show_note_names,
      :note_names_in_edit_only,
      :letter_staves,
      :midi_length
    ])
    |> validate_all_times_needs_names()
    |> update_change(:score_ink_dark, &downcase_color/1)
    |> validate_format(:score_ink_dark, ~r/^#[0-9a-f]{6}$/,
      message: "must be a color like #ffcc66"
    )
    |> validate_change(:score_ink_dark, fn :score_ink_dark, color ->
      if Regex.match?(~r/^#[0-9a-f]{6}$/, color) and contrast_on_black(color) < 7,
        do: [score_ink_dark: "is too dark to read on black"],
        else: []
    end)
  end

  # WCAG 2 contrast ratio of a #rrggbb color against black.
  defp contrast_on_black("#" <> hex) do
    [r, g, b] =
      for <<channel::binary-size(2) <- hex>> do
        c = String.to_integer(channel, 16) / 255
        if c <= 0.04045, do: c / 12.92, else: :math.pow((c + 0.055) / 1.055, 2.4)
      end

    (0.2126 * r + 0.7152 * g + 0.0722 * b + 0.05) / 0.05
  end

  # No ink (nil) is the default, white.
  defp downcase_color(nil), do: nil
  defp downcase_color(color), do: String.downcase(color)

  # Naming notes at all times (edit-only off) needs note names shown (the
  # switch is locked while they're not). Hiding names leaves it as it is,
  # unused.
  defp validate_all_times_needs_names(changeset) do
    edit_only = get_change(changeset, :note_names_in_edit_only)

    case {edit_only, get_field(changeset, :show_note_names)} do
      {false, false} -> add_error(changeset, :note_names_in_edit_only, "needs note names shown")
      _allowed -> changeset
    end
  end

  @doc """
  A user changeset for registering or changing the email.

  It requires the email to change otherwise an error is added.

  ## Options

    * `:validate_unique` - Set to false if you don't want to validate the
      uniqueness of the email, useful when displaying live validations.
      Defaults to `true`.
  """
  @spec email_changeset(t(), map()) :: Ecto.Changeset.t()
  @spec email_changeset(t(), map(), keyword()) :: Ecto.Changeset.t()
  def email_changeset(user, attrs, opts \\ []) do
    user
    |> cast(attrs, [:email])
    |> validate_email(opts)
  end

  defp validate_email(changeset, opts) do
    changeset =
      changeset
      |> validate_required([:email])
      |> validate_format(:email, ~r/^[^@,;\s]+@[^@,;\s]+$/,
        message: "must have the @ sign and no spaces"
      )
      |> validate_length(:email, max: 160)

    if Keyword.get(opts, :validate_unique, true) do
      changeset
      |> unsafe_validate_unique(:email, DrawMusic.Repo)
      |> unique_constraint(:email)
      |> validate_email_changed()
    else
      changeset
    end
  end

  defp validate_email_changed(changeset) do
    if get_field(changeset, :email) && get_change(changeset, :email) == nil do
      add_error(changeset, :email, "did not change")
    else
      changeset
    end
  end

  @doc """
  A user changeset for changing the password.

  It is important to validate the length of the password, as long passwords may
  be very expensive to hash for certain algorithms.

  ## Options

    * `:hash_password` - Hashes the password so it can be stored securely
      in the database and ensures the password field is cleared to prevent
      leaks in the logs. If password hashing is not needed and clearing the
      password field is not desired (like when using this changeset for
      validations on a LiveView form), this option can be set to `false`.
      Defaults to `true`.
  """
  @spec password_changeset(t(), map()) :: Ecto.Changeset.t()
  @spec password_changeset(t(), map(), keyword()) :: Ecto.Changeset.t()
  def password_changeset(user, attrs, opts \\ []) do
    user
    |> cast(attrs, [:password])
    |> validate_confirmation(:password, message: "does not match password")
    |> validate_password(opts)
  end

  defp validate_password(changeset, opts) do
    changeset
    |> validate_required([:password])
    |> validate_length(:password, min: 12, max: 72)
    # Examples of additional password validation:
    # |> validate_format(:password, ~r/[a-z]/, message: "at least one lower case character")
    # |> validate_format(:password, ~r/[A-Z]/, message: "at least one upper case character")
    # |> validate_format(:password, ~r/[!?@#$%^&*_0-9]/, message: "at least one digit or punctuation character")
    |> maybe_hash_password(opts)
  end

  defp maybe_hash_password(changeset, opts) do
    hash_password? = Keyword.get(opts, :hash_password, true)
    password = get_change(changeset, :password)

    if hash_password? && password && changeset.valid? do
      changeset
      # If using Bcrypt, then further validate it is at most 72 bytes long
      |> validate_length(:password, max: 72, count: :bytes)
      # Hashing could be done with `Ecto.Changeset.prepare_changes/2`, but that
      # would keep the database transaction open longer and hurt performance.
      |> put_change(:hashed_password, Bcrypt.hash_pwd_salt(password))
      |> delete_change(:password)
    else
      changeset
    end
  end

  @doc """
  Confirms the account by setting `confirmed_at`.
  """
  @spec confirm_changeset(t()) :: Ecto.Changeset.t()
  def confirm_changeset(user) do
    now = DateTime.utc_now(:second)
    change(user, confirmed_at: now)
  end

  @doc """
  Verifies the password.

  If there is no user or the user doesn't have a password, we call
  `Bcrypt.no_user_verify/0` to avoid timing attacks.
  """
  @spec valid_password?(t() | nil, String.t()) :: boolean()
  def valid_password?(%DrawMusic.Accounts.User{hashed_password: hashed_password}, password)
      when is_binary(hashed_password) and byte_size(password) > 0 do
    Bcrypt.verify_pass(password, hashed_password)
  end

  def valid_password?(_, _) do
    Bcrypt.no_user_verify()
    false
  end
end
