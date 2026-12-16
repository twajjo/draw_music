defmodule DrawMusicWeb.DropdownTest do
  use DrawMusicWeb.ConnCase, async: true

  import Phoenix.LiveViewTest

  alias DrawMusicWeb.Dropdown

  # A menu whose items change what it shows (the Mixer's M, S and sliders)
  # is patched on each change: the patch must leave it open.
  test "the server's patches leave an open menu open" do
    html =
      render_component(&Dropdown.dropdown/1,
        id: "menu",
        summary: [%{inner_block: fn _changed, _args -> "Open" end}],
        inner_block: [%{inner_block: fn _changed, _args -> "Items" end}]
      )

    [mounted] =
      html
      |> LazyHTML.from_fragment()
      |> LazyHTML.query("details#menu")
      |> LazyHTML.attribute("phx-mounted")

    assert mounted =~ "ignore_attrs"
    assert mounted =~ "open"
  end
end
