# Simple Cards

A UI-based card system for **Godot 4.7.2+** with draggable cards, custom faces, hands, piles, slots and animated transfers. Your game controls rules, turns, scoring and networking.

![Cards in the draw and discard example](github/assets/balatro_example_new.gif)

## Get started

Copy [addons/simple_cards/](addons/simple_cards/) into your project’s `addons/` directory. Enable **SimpleCards** in **Project → Project Settings → Plugins**. To use the standard deck, also copy [examples/cards/](examples/cards/) to the same path.

To explore the examples, open this repository’s `project.godot` and run a scene with **F6**.

- [Draw and discard](examples/balatro/BalatroExample.tscn) demonstrates selection, modifiers, sorting and pile previews.
- [Solitaire](examples/solitaire/SolitaireExample.tscn) demonstrates stacking rules, transfers and undo.
- [Macau](examples/multiplayer/macau.tscn) demonstrates private hands and host-run rules for two to six players.

## Documentation

You can edit a [guide](docs/pages/) or the [changelog](docs/pages/changelog.html) directly on GitHub.

To preview the site locally, use Node.js 24 and Godot 4.7.2. Run these commands from the repository root.

```sh
npm ci --prefix docs
npm run build --prefix docs
```

If the `godot` command is unavailable, set `GODOT` to the full path of the editor executable before building.

Open `docs/dist/index.html` in a browser. The site works offline.

[MIT license](LICENSE)
