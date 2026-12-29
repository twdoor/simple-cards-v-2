# Simple Cards

Build card games in **Godot 4.7.2+**. Design a card face once with Godot Controls, then use it in a draggable 2D hand or on a 3D table.

[Documentation](https://twdoor.github.io/simple-cards-v-2/) · [API reference](https://twdoor.github.io/simple-cards-v-2/api.html) · [Changelog](https://twdoor.github.io/simple-cards-v-2/changelog.html)

[![Simple Cards with five playing cards standing on a 3D table](github/assets/media/feature.webp)](examples/card_3d/Card3DExample.tscn)

- **2D** — Deal cards into hands, drag them between slots and animate transfers to piles.
- **3D** — Put `CardMesh3D` under an `Area3D` for clicks or a `RigidBody3D` for physics. Cards share baked textures and reuse your existing layouts.
- **Game logic** — You decide the rules, turns and scoring. Use `CardTable` snapshots to save a table or send each player their own view.

## Get started

1. Download the [addon](https://github.com/twdoor/simple-cards-v-2/releases/latest/download/addon.zip) and copy [addons/simple_cards/](addons/simple_cards/) into your project’s `addons/` directory.
2. Enable **SimpleCards** in **Project → Project Settings → Plugins**.
3. [Create your first 2D card](https://twdoor.github.io/simple-cards-v-2/first-card.html) or [flip a card in 3D](https://twdoor.github.io/simple-cards-v-2/cards-3d.html). Both guides start with just the addon.

**3D cards require Simple Cards 2.16 or later.** If your release is missing `CardMesh3D`, use the addon and examples from this checkout together.

## Try the examples

Open `project.godot` from this repository or the [full project download](https://github.com/twdoor/simple-cards-v-2/releases/latest/download/project.zip). Open a scene below and press **F6**. All four examples use the [same standard deck](examples/cards/standard_deck/standard_deck.tres).

| [3D table](examples/card_3d/Card3DExample.tscn) | [Draw and discard](examples/balatro/BalatroExample.tscn) |
| --- | --- |
| [![Standing and fallen cards on a 3D table](github/assets/media/3d-physics.webp)](examples/card_3d/Card3DExample.tscn) | [![A royal flush above the player's hand](github/assets/media/draw-and-discard.webp)](examples/balatro/BalatroExample.tscn) |
| Flip a card, drop it onto the table or compare 52 and 200 rotating cards. | Select cards, apply modifiers and sort your hand. [Watch the demo](github/assets/balatro_example_new.gif). |
| **[Solitaire](examples/solitaire/SolitaireExample.tscn)** | **[Multiplayer Macau](examples/multiplayer/macau.tscn)** |
| [![Seven columns in Solitaire](github/assets/media/solitaire.webp)](examples/solitaire/SolitaireExample.tscn) | [![A private hand in a two-player Macau game](github/assets/media/macau.webp)](examples/multiplayer/macau.tscn) |
| Drag a run between columns, reveal a card and undo the move. | Host a game for two to six players and keep each hand private. |

To use the deck in your own game, copy [examples/cards/](examples/cards/) to the same path in your project and [refresh the layouts](https://twdoor.github.io/simple-cards-v-2/installation.html#use-the-standard-deck).

## Documentation

Start with [installation](https://twdoor.github.io/simple-cards-v-2/installation.html) or [deal a hand](https://twdoor.github.io/simple-cards-v-2/dealing.html). For the latest changes, see [upgrading from 2.15](https://twdoor.github.io/simple-cards-v-2/changelog.html#upgrading-from-215). If you’re upgrading from 2.14, check the [breaking changes](https://twdoor.github.io/simple-cards-v-2/changelog.html#version-215) and [multiplayer migration guide](https://twdoor.github.io/simple-cards-v-2/multiplayer.html#migrating-from-214).

<details>
<summary>Preview the documentation locally</summary>

To preview the site locally, use Node.js 24 and Godot 4.7.2. Run these commands from the repository root.

```sh
npm ci --prefix docs
npm run build --prefix docs
```

If the `godot` command is unavailable, set `GODOT` to the full path of the editor executable before building.

Open `docs/dist/index.html` in a browser. The site works offline.

</details>

[MIT license](LICENSE)
