# Simple Cards

A UI-based card system for **Godot 4.7.2+** with draggable cards, custom faces, hands, piles, slots and animated transfers. Your game controls rules, turns, scoring and networking.

[Documentation](https://twdoor.github.io/simple-cards-v-2/) · [API reference](https://twdoor.github.io/simple-cards-v-2/api.html) · [Changelog](https://twdoor.github.io/simple-cards-v-2/changelog.html)

![Cards in the draw and discard example](github/assets/balatro_example_new.gif)

## Get started

Download the [addon](https://github.com/twdoor/simple-cards-v-2/releases/latest/download/addon.zip) and copy [addons/simple_cards/](addons/simple_cards/) into your project’s `addons/` directory. Enable **SimpleCards** in **Project → Project Settings → Plugins** and [create your first card](https://twdoor.github.io/simple-cards-v-2/first-card.html).

To try the examples, download the [full project](https://github.com/twdoor/simple-cards-v-2/releases/latest/download/project.zip), open `project.godot` and run a scene with **F6**. To use the standard deck in your own game, copy [examples/cards/](examples/cards/) to the same path in your project.

- [Draw and discard](examples/balatro/BalatroExample.tscn) demonstrates selection, modifiers, sorting and pile previews.
- [Solitaire](examples/solitaire/SolitaireExample.tscn) demonstrates stacking rules, transfers and undo.
- [Macau](examples/multiplayer/macau.tscn) demonstrates private hands and host-run rules for two to six players.

## Documentation

Start with [installation](https://twdoor.github.io/simple-cards-v-2/installation.html) or [deal a hand](https://twdoor.github.io/simple-cards-v-2/dealing.html). If you’re upgrading from 2.14, check the [breaking changes](https://twdoor.github.io/simple-cards-v-2/changelog.html#version-215) and [multiplayer migration guide](https://twdoor.github.io/simple-cards-v-2/multiplayer.html#migrating-from-214).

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
