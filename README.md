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

The documentation site includes tutorials, a searchable API reference, the changelog and contributor guides. Build it from the repository root with Node.js 24 and Godot 4.7.2. Set `GODOT` to the editor executable if it’s unavailable through Godot Hub or your PATH.

```sh
npm ci --prefix docs
npm run build --prefix docs
```

Open `docs/dist/index.html` in a browser. The site works offline. To contribute, edit the [site pages](docs/pages/) and follow **Contributing → Writing docs** on the site.

[MIT license](LICENSE)
