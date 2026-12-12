# Named Workspaces

Name your Hyprland workspaces from the Omarchy bar, and have the names come back after you log out.

<img src="assets/screenshot.png" width="470" alt="The Omarchy bar showing named workspaces: Browsing, Coding, Blender 3D, Music and Chat, with unnamed workspaces shown by number">

This plugin replaces Omarchy's stock **Workspaces** bar widget. It looks and works the same: click to focus, click the current workspace to change its layout, and scroll to move between workspaces. It adds:

- **Right-click a workspace** to name it.
- **A rename command** you can bind to a key.
- **Saved names.** Every rename is saved, however you made it: from the bar, the key, or a plain `hyprctl dispatch`. Hyprland forgets names at logout and when it drops an empty workspace, and the plugin puts them back.
- **Unnamed workspaces** show their number, as before.

## Install

```bash
omarchy plugin add https://github.com/ArtBIT/omarchy-named-workspaces.git --enable
```

Install it in the bar section where the stock **Workspaces** widget is (usually `left`), then turn the stock widget off so the two don't both handle Omarchy's workspace commands:

```bash
omarchy plugin disable omarchy.workspaces
```

Requires `jq`, which Omarchy already ships.

### Rename key

A plugin can't add keybindings itself. To rename the focused workspace with a key, add this to `~/.config/hypr/bindings.lua`:

```lua
o.bind("SUPER + ALT + N", "Rename workspace", "omarchy-shell artbit.named-workspaces rename")
```

## Use

- **Name:** right-click a workspace, or press your rename key, then type a name.
- **Remove a name:** rename the workspace and leave the name empty. It goes back to its number.
- **From a terminal:**

  ```bash
  ~/.config/omarchy/plugins/artbit.named-workspaces/rename.sh [--id N] [name]
  ```

  Without a name, it opens the prompt. Without `--id`, it renames the focused workspace.

You can name a workspace that doesn't exist yet: Hyprland gives it the name when it is created. Names can be up to 40 characters. The bar cuts names longer than `maxLabelLength` with "…" and shows the full name on hover.

## Settings

Add these to the widget's entry in `~/.config/omarchy/shell.json`:

```json
{ "id": "artbit.named-workspaces", "showNumber": false, "maxLabelLength": 16 }
```

| Setting | Default | Meaning |
|---|---|---|
| `showNumber` | `true` | Show the workspace number before its name. |
| `maxLabelLength` | `24` | Longest name, in characters, shown on the bar. |

A vertical bar shows numbers only, since names don't fit.

## IPC

```bash
omarchy-shell artbit.named-workspaces rename           # prompt for the focused workspace
omarchy-shell artbit.named-workspaces restore          # reapply every saved name
omarchy-shell artbit.named-workspaces remember 7 Mail  # save a name for workspace 7
```

## How names are stored

Names are kept in `~/.local/state/artbit.named-workspaces/names.json`, keyed by workspace ID and without the number:

```json
{ "1": "Browsing", "2": "Code" }
```

Hyprland gets the bare name (for example `Browsing`), and the bar adds the number. Workspace IDs follow Omarchy's blocks of ten per monitor, so a name stays with its monitor. To forget every name, delete the file and restart the shell with `omarchy restart shell`.

With several monitors, the bar on the first monitor saves and restores names. The others only display them.

Renames made while the shell isn't running, for example during `omarchy restart shell` or while the bar reloads after a `shell.json` change, are saved when the widget starts: it checks Hyprland's current names once on load. A workspace that only has its number at that point is treated as forgotten and gets its saved name back. To remove a name, use the empty-name rename while the bar is running.

## Translations

The prompt text lives in `i18n/<language>.json`, and the shell picks up language changes without a restart. English and Serbian are included. To add a language, copy `i18n/en.json` to the language's Omarchy code (for example `de.json`) and translate it.

## Tests

```bash
bash tests/rename_test.sh
```

## Staying current with Omarchy

`NamedWorkspaces.qml` is a copy of Omarchy's `shell/plugins/bar/widgets/Workspaces.qml` with the naming features added. All of the additions sit in one block marked `Workspace names`, plus a few lines in the event handler and the button. After an Omarchy release changes the stock widget, compare it with this file and bring the changes over.

## License

MIT. Contains code from [Omarchy](https://github.com/omacom/omarchy), MIT, Copyright (c) David Heinemeier Hansson. See [LICENSE](LICENSE).
