# Simple Cards

A UI-based card system for **Godot 4.7.2+**. Build card games with draggable cards, custom faces, hands, piles, slots, and animated transfers.

![Cards in the Balatro example](github/assets/balatro_example_new.gif)

Simple Cards handles card presentation and interaction. Your game scripts define rules, scoring, turns, and win conditions. For multiplayer, the optional **experimental** `CardTable` helper captures and restores card state. Your game owns networking.

## Try the examples

Open `project.godot` in Godot, let the import finish, then open one of these scenes and press **F6** (Run Current Scene):

| Example | Scene | What it demonstrates |
| --- | --- | --- |
| Balatro style | [BalatroExample.tscn](examples/balatro/BalatroExample.tscn) | Selection, sorting, modifiers, draw/discard, and pile previews |
| Solitaire | [SolitaireExample.tscn](examples/solitaire/SolitaireExample.tscn) | Stacking rules, custom transfers, and undo |
| Multiplayer Macau | [macau.tscn](examples/multiplayer/macau.tscn) | Host-run rules, private hands, and snapshot updates for 2–6 players |

For Macau, run multiple instances, host in one, join from the others, then press **Start** on the host. See the [multiplayer guide](github/MULTIPLAYER.md) for the rules and snapshot example.

The shared [standard deck](examples/cards/standard_deck/) contains 52 card resources, a deck definition, and front/back layouts. For a published game using the addon, try [G.U.I](https://twdoor.itch.io/gui).

## Install in your project

1. Copy `addons/simple_cards/` into your project's `addons/` directory.
2. Open **Project → Project Settings → Plugins** and enable **SimpleCards**.
3. Confirm the **Card Layouts** dock appears. The plugin also registers the `CardGlobal` runtime autoload.

The addon does not require the examples. Copy example assets separately if you want to use the standard deck or its faces.

**Next: [Create your first card](github/GETTING_STARTED.md).** The tutorial covers card data, a custom face, layout assignment, spawning, and moving the card into a hand.

## How the pieces fit together

| Type | Responsibility |
| --- | --- |
| `CardResource` | Your card's data and front/back layout IDs |
| `CardLayout` | The Controls that display a face |
| `Card` | A live card: input, dragging, flipping, and movement |
| `CardHand`, `CardPile`, `CardSlot` | Containers that arrange and accept cards |
| `ContainerShape` | Positions and rotations for a line, arc, grid, stack, or custom arrangement |
| `CardDeck`, `CardDeckManager` | A deck definition and creation of its cards into a pile |

The [viewport layout example](examples/cards/viewport_layout) shows how to compose a card face with an ordered shader stack.

Keep game rules in your own controllers. Use the public transfer APIs so container membership and animations stay consistent.

## Documentation

| I want to… | Read |
| --- | --- |
| Make my first card | [Getting started](github/GETTING_STARTED.md) |
| Design faces, previews, and shader effects | [Card layouts](github/LAYOUTS.md) |
| Look up properties, methods, and signals | [API reference](github/API.md) |
| Connect a card table to my game’s networking | [Multiplayer and snapshots](github/MULTIPLAYER.md) |
| Understand or extend the addon | [Architecture](github/ARCHITECTURE.md) |
| Run regression checks | [Validation](github/VALIDATION.md) |
| Package and verify a release | [Releasing](github/RELEASING.md) |
| See version history | [Changelog](github/CHANGELOG.md) |

## Export your game

Keep the plugin enabled and use **Export all resources**. The export plugin includes the layout-cache JSON automatically. If you export selected resources, explicitly include every custom layout scene and card resource used at runtime. See [Card layouts](github/LAYOUTS.md#export-layouts).

## Contribute

Read [Architecture](github/ARCHITECTURE.md) for ownership boundaries. Save your changes, then run `tests/run_tests.gd` from Godot's Script Editor with **File → Run** (Ctrl+Shift+X). See [Validation](github/VALIDATION.md) for headless commands and coverage limitations.

The project is distributed under the [LICENSE](LICENSE).
