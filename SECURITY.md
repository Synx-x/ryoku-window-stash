# Security policy

Report a vulnerability through GitHub private vulnerability reporting: open the
**Security** tab of this repository and choose **Report a vulnerability**. Do not
open a public issue for a security problem.

Include the plugin version from `manifest.json`, the steps to reproduce, and what
an attacker gains. Expect a first reply within 7 days.

## What this plugin can touch

- It runs `python3`, `hyprctl`, `grim`, `notify-send` and `pkill` as your user.
- It reads Hyprland window state and process memory use.
- It writes window previews under `$XDG_CACHE_HOME/ryoku/plugins/window-stash/`
  and stash state under `~/.cache/hypr/`.
- It makes no network requests and requests no elevated access.

A finding that breaks one of those limits is in scope.
