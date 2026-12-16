# Named Workspaces

Name your Hyprland workspaces from the Omarchy bar, and have the names come back after you log out.

<img src="assets/screenshot.png" width="470" alt="The Omarchy bar showing named workspaces: Browsing, Coding, Blender 3D, Music and Chat, with unnamed workspaces shown by number">

This plugin replaces Omarchy's stock **Workspaces** bar widget. It looks and works the same: click to focus, click the current workspace to change its layout, and scroll to move between workspaces. It adds:

- **Right-click a workspace** to name it.
- **A rename command** you can bind to a key.
- **Saved names.** Every rename is saved, however you made it: from the bar, the key, or a plain `hyprctl dispatch`. Hyprland forgets names at logout and when it drops an empty workspace, and the plugin puts them back.
- **Projects.** Save the current set of names as a project, like "Game dev" or "Writing", and switch between projects from a picker. Middle-click the bar to open it.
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

For the projects picker, add:

```lua
o.bind("SUPER + ALT + SHIFT + N", "Workspace projects", "omarchy-shell artbit.named-workspaces projects")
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

## Projects

A project is a saved set of workspace names. Middle-click the bar (or use the IPC call or your key) to open the picker, where you can:

- **Save current names as a project.** If a project already has that name, you're asked before it's replaced.
- **Update the current project** (the one you loaded or saved last) with the names you have now.
- **Load a project** by picking it. Each project shows a summary of its names.
- **Delete a project**, after a confirmation.

Loading replaces your current names. Workspaces the project doesn't name go back to their numbers, and workspaces that don't exist yet get their names when Hyprland creates them. Only names are switched: windows stay where they are.

From a terminal:

```bash
~/.config/omarchy/plugins/artbit.named-workspaces/projects.sh            # the picker
~/.config/omarchy/plugins/artbit.named-workspaces/projects.sh list       # project names
~/.config/omarchy/plugins/artbit.named-workspaces/projects.sh show NAME  # a project's names as JSON
~/.config/omarchy/plugins/artbit.named-workspaces/projects.sh save NAME
~/.config/omarchy/plugins/artbit.named-workspaces/projects.sh load NAME
~/.config/omarchy/plugins/artbit.named-workspaces/projects.sh delete NAME
~/.config/omarchy/plugins/artbit.named-workspaces/projects.sh current    # the project loaded or saved last
```

Projects are kept in `~/.config/artbit.named-workspaces/projects.json`, separate from the names in use, so you can back them up with the rest of your config:

```json
{
  "Game dev": { "1": "Browsing", "2": "Godot", "3": "Blender 3D" },
  "Writing": { "1": "Research", "2": "Draft" }
}
```

If that file is ever not a JSON object, the plugin refuses to change it rather than overwrite it.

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
omarchy-shell artbit.named-workspaces projects         # open the projects picker
```

After updating the plugin, run `omarchy restart shell`. The bar reloads the widget when its files change, but new IPC calls only answer after a restart.

## How names are stored

Names are kept in `~/.local/state/artbit.named-workspaces/names.json`, keyed by workspace ID and without the number:

```json
{ "1": "Browsing", "2": "Code" }
```

Hyprland gets the bare name (for example `Browsing`), and the bar adds the number. Workspace IDs follow Omarchy's blocks of ten per monitor, so a name stays with its monitor. To forget every name, delete the file and restart the shell with `omarchy restart shell`.

With several monitors, the bar on the first monitor saves and restores names. The others only display them.

Renames made while the shell isn't running, for example during `omarchy restart shell` or while the bar reloads after a `shell.json` change, are saved when the widget starts: it checks Hyprland's current names once on load. A workspace that only has its number at that point is treated as forgotten and gets its saved name back. To remove a name, use the empty-name rename while the bar is running.

## Translations

The plugin's text lives in `i18n/<language>.json`, The bar picks up language changes without a restart, and the scripts read the language each time they run. English and Serbian are included. To add a language, copy `i18n/en.json` to the language's Omarchy code (for example `de.json`) and translate it.

## Tests

```bash
bash tests/rename_test.sh
bash tests/projects_test.sh
```

## Staying current with Omarchy

`NamedWorkspaces.qml` is a copy of Omarchy's `shell/plugins/bar/widgets/Workspaces.qml` with the naming features added. All of the additions sit in one block marked `Workspace names`, plus a few lines in the event handler and the button. After an Omarchy release changes the stock widget, compare it with this file and bring the changes over.

## License

MIT. Contains code from [Omarchy](https://github.com/omacom/omarchy), MIT, Copyright (c) David Heinemeier Hansson. See [LICENSE](LICENSE).
