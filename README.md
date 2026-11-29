# Window Stash

A community Ryoku QS Bar plugin for stashing any number of Hyprland windows and restoring them without taking focus.

![Window Stash grouped with the workspace controls in the Ryoku bar](assets/preview-widget.png)

## Install

```sh
ryoku plugin add https://github.com/Synx-x/ryoku-window-stash.git --bar --yes
```

The adapter calls `~/user_scripts/hypr/window_stash.py`. This repository includes
the matching engine source at `bin/window_stash.py`; keep the installed script
in sync with that file through your central-home setup. The plugin appears in
**QS Bar Settings > Community** after installation.

## Use

- Press **Super+C** to stash the focused window.
- Click the window-to-inbox icon to open the stash carousel. It uses the same
  skewed-slice layout as the Ryoku wallpaper carousel and floats over the desktop.
- Press Left or Right, Tab, or scroll to move between window previews.
- Press Enter or click the centre card to restore that window. Press Delete to
  close it.
- Type to filter by title, app class, or source workspace. Press Escape to clear
  the filter, then press it again or click outside the carousel to close.
- Click the restore arrow or **Restore latest** to bring back the newest window.
- Stashing and restoring keep focus on the main workspace. Restored windows
  return to their source workspace without taking focus.

Put Window Stash next to Workspaces and group them in QS Bar Settings to show
both controls in one capsule.

## Settings

| Setting | Default | Description |
| --- | --- | --- |
| `showCount` | `true` | Show the number of stashed windows on the bar. |

## What runs and reads

The plugin runs `python3` and its `bin/stash.py` adapter. The adapter calls the
user-managed `~/user_scripts/hypr/window_stash.py` engine, which reads Hyprland
window state, process information, and its stash state under `~/.cache/hypr/`.
When a window is stashed, `grim` captures its visible window area before it is
moved. The PNG preview is stored under
`$XDG_CACHE_HOME/ryoku/plugins/window-stash/previews/` (or `~/.cache` when
`XDG_CACHE_HOME` is unset) and removed when that window leaves the stash. The
engine uses `hyprctl`, `notify-send`, and `pkill` for window actions and status
refresh. It makes no network requests and requests no elevated access.

## Validate or install from a checkout

```sh
ryoku plugin validate .
ryoku plugin add . --bar --yes
```

## License

MIT. See [LICENSE](LICENSE).

## Author

Synx-x <Synx-x@users.noreply.github.com>.
