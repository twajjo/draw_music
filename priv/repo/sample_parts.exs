# A score with several parts in a user's library, for trying the editor on
# stacked staves before the parts dialog can make one (development only):
#
#     mix run priv/repo/sample_parts.exs you@example.com
#
# It adds "Parts sample" in D major: a piano version 1, which every
# composition starts with, and the flute, viola and piano arrangement's
# version 1, eight bars of half notes. Run again, it adds another version
# of that arrangement.

alias DrawMusic.{Accounts, Library}
alias DrawMusic.Accounts.Scope
alias DrawMusic.Music.{Duration, Measure, Note, Part, Pitch, Score}

defmodule SampleParts do
  @moduledoc false

  @half Duration.ticks(:half)

  # Each staff's two half notes per bar, in scientific pitch notation.
  @lines [
    {:flute, :treble, ["A5", "F#5"]},
    {:viola, :alto, ["D4", "A3"]},
    {:piano, :treble, ["D5", "E5"]},
    {:piano, :bass, ["D3", "A2"]}
  ]

  # The parts in score order, top to bottom.
  def ordered(parts), do: [parts.flute, parts.viola, parts.piano]

  def score(parts) do
    %{Score.new() | parts: ordered(parts), measures: for(_bar <- 1..8, do: bar(parts))}
  end

  defp bar(parts) do
    notes =
      for {part, staff, pitches} <- @lines,
          {name, i} <- Enum.with_index(pitches) do
        {:ok, {step, alter}} = Pitch.parse(name)

        %Note{
          id: Ecto.UUID.generate(),
          part_id: parts[part].id,
          staff: staff,
          offset: i * @half,
          value: :half,
          step: step,
          alter: alter
        }
      end

    %{Measure.new() | notes: notes}
  end
end

email =
  case System.argv() do
    [email] -> email
    _other -> Mix.raise("Usage: mix run priv/repo/sample_parts.exs you@example.com")
  end

user = Accounts.get_user_by_email(email) || Mix.raise("No user with the email #{email}")
scope = Scope.for_user(user)
key = %{sf: 2, mode: :major}

parts = %{
  flute: %{Part.grand(73) | name: "Flute", short_name: "Fl.", layout: :treble},
  viola: %{Part.grand(41) | name: "Viola", short_name: "Vla.", layout: :alto},
  piano: %{Part.grand(0) | name: "Piano", short_name: "Pno."}
}

if Library.get_composition_by_name(scope, "Parts sample") == nil do
  {:ok, _piano} = Library.create_composition(scope, %{name: "Parts sample"}, key, %{})
end

composition = Library.get_composition_by_name(scope, "Parts sample")

{:ok, version} =
  Library.save_in_arrangement(scope, composition, key, SampleParts.ordered(parts), %{
    score: SampleParts.score(parts)
  })

IO.puts("Added Parts sample, for Flute, Viola and Piano, version #{version.number}.")
