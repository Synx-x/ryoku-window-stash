#!/usr/bin/env python3
import hashlib
import html
import json
import os
import signal
import subprocess
import tempfile
import time
from contextlib import contextmanager
from fcntl import LOCK_EX, LOCK_UN, flock
import sys
from pathlib import Path


STATE_PATH = Path.home() / ".cache" / "hypr" / "window_stash_stack.json"
LOCK_PATH = STATE_PATH.with_suffix(".lock")
PREVIEW_DIR = Path(os.environ.get("XDG_CACHE_HOME") or Path.home() / ".cache") / "ryoku" / "plugins" / "window-stash" / "previews"
SPECIAL_WORKSPACE = "special:stash"
DISPATCH_WAIT_SECONDS = 1.5
DISPATCH_POLL_SECONDS = 0.05
TERMINATE_GRACE_SECONDS = 1.0
PROTECTED_PROCESS_NAMES = {"hyprland", "waybar", "systemd", "window_stash.py"}


def run_json(*args: str):
    output = subprocess.check_output(args, text=True, timeout=5)
    return json.loads(output)


def run_dispatch(dispatcher: str, argument: str) -> None:
    """Dispatch through Hyprland's Lua API (the legacy IPC dispatch is removed)."""
    def lua_string(value: str) -> str:
        return '"' + value.replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n").replace("\r", "\\r") + '"'

    if dispatcher == "fullscreen":
        action = "set" if argument == "1" else "unset"
        call = f'hl.dsp.window.fullscreen({{ mode = "fullscreen", action = "{action}" }})'
    elif dispatcher == "movetoworkspacesilent":
        workspace, marker, selector = argument.rpartition(",address:")
        if not marker or not workspace or not selector:
            raise ValueError("Invalid window move selector")
        call = f'hl.dsp.window.move({{ workspace = {lua_string(workspace)}, window = {lua_string("address:" + selector)}, silent = true, follow = false }})'
    elif dispatcher == "focuswindow":
        call = f'hl.dsp.focus({{ window = {lua_string(argument)} }})'
    elif dispatcher == "togglespecialworkspace":
        call = f'hl.dsp.workspace.toggle_special({lua_string(argument)})'
    elif dispatcher == "closewindow":
        call = f'hl.dsp.window.close({{ window = {lua_string(argument)} }})'
    else:
        raise ValueError(f"Unsupported Hyprland dispatcher: {dispatcher}")
    subprocess.run(["hyprctl", "eval", f"hl.dispatch({call})"], check=True, timeout=5, capture_output=True, text=True)


def notify(summary: str, body: str) -> None:
    subprocess.run(["notify-send", summary, body], check=False, timeout=5)


def refresh_waybar() -> None:
    subprocess.run(["pkill", "-RTMIN+12", "waybar"], check=False, timeout=2)


def process_name(pid: int) -> str:
    try:
        return Path(f"/proc/{pid}/comm").read_text(encoding="utf-8").strip().lower()
    except OSError:
        return ""


def process_tree(root_pid: int) -> set[int]:
    """Return the root process and all descendants visible in /proc."""
    children: dict[int, list[int]] = {}
    for status_path in Path("/proc").glob("*/status"):
        try:
            pid = int(status_path.parent.name)
            parent = 0
            for line in status_path.read_text(encoding="utf-8").splitlines():
                if line.startswith("PPid:"):
                    parent = int(line.split()[1])
                    break
            children.setdefault(parent, []).append(pid)
        except (OSError, ValueError, IndexError):
            continue

    result = {root_pid}
    pending = [root_pid]
    while pending:
        parent = pending.pop()
        for child in children.get(parent, []):
            if child not in result:
                result.add(child)
                pending.append(child)
    return result


def process_exists(pid: int) -> bool:
    try:
        os.kill(pid, 0)
    except (ProcessLookupError, PermissionError):
        return False
    except OSError:
        return False
    return True


def terminate_process_tree(root_pid: int) -> bool:
    if root_pid <= 1 or root_pid == os.getpid():
        return False

    tree = process_tree(root_pid)
    if any(process_name(pid) in PROTECTED_PROCESS_NAMES for pid in tree):
        return False

    def send(sig: signal.Signals) -> None:
        for pid in sorted(process_tree(root_pid), reverse=True):
            try:
                os.kill(pid, sig)
            except (ProcessLookupError, PermissionError):
                pass

    send(signal.SIGTERM)
    deadline = time.monotonic() + TERMINATE_GRACE_SECONDS
    while time.monotonic() < deadline:
        if not process_exists(root_pid):
            return True
        time.sleep(DISPATCH_POLL_SECONDS)

    send(signal.SIGKILL)
    deadline = time.monotonic() + TERMINATE_GRACE_SECONDS
    while time.monotonic() < deadline:
        if not process_exists(root_pid):
            return True
        time.sleep(DISPATCH_POLL_SECONDS)
    return not process_exists(root_pid)


@contextmanager
def state_lock():
    """Serialize all readers and writers that can mutate the stash state."""
    LOCK_PATH.parent.mkdir(parents=True, exist_ok=True)
    with LOCK_PATH.open("a+", encoding="utf-8") as handle:
        flock(handle.fileno(), LOCK_EX)
        try:
            yield
        finally:
            flock(handle.fileno(), LOCK_UN)


def load_stack() -> list[dict]:
    if not STATE_PATH.exists():
        return []

    try:
        data = json.loads(STATE_PATH.read_text(encoding="utf-8"))
    except OSError:
        return []
    except json.JSONDecodeError:
        # Leave the bad file untouched. The next successful save replaces it
        # atomically, and an operator can still inspect the original.
        return []

    if not isinstance(data, list):
        return []

    return [item for item in data if isinstance(item, dict)]


def save_stack(stack: list[dict]) -> None:
    STATE_PATH.parent.mkdir(parents=True, exist_ok=True)
    payload = json.dumps(stack, ensure_ascii=False)
    fd, temporary = tempfile.mkstemp(
        prefix=f".{STATE_PATH.name}.", dir=STATE_PATH.parent
    )
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as handle:
            handle.write(payload)
            handle.flush()
            os.fsync(handle.fileno())
        os.replace(temporary, STATE_PATH)
        directory_fd = os.open(STATE_PATH.parent, os.O_DIRECTORY)
        try:
            os.fsync(directory_fd)
        finally:
            os.close(directory_fd)
    finally:
        try:
            os.unlink(temporary)
        except FileNotFoundError:
            pass


def preview_path(address: str) -> Path:
    """Return the cache path for one window's captured preview."""
    key = hashlib.sha256(address.encode("utf-8")).hexdigest()
    return PREVIEW_DIR / f"{key}.png"


def capture_preview(window: dict) -> str:
    """Capture the focused window before it is moved to the hidden stash workspace."""
    address = window.get("address")
    geometry = window.get("at")
    size = window.get("size")
    if not isinstance(address, str) or not isinstance(geometry, list) or not isinstance(size, list):
        return ""
    if len(geometry) < 2 or len(size) < 2:
        return ""
    try:
        x, y = int(geometry[0]), int(geometry[1])
        width, height = int(size[0]), int(size[1])
    except (TypeError, ValueError):
        return ""
    if width < 1 or height < 1:
        return ""

    destination = preview_path(address)
    try:
        PREVIEW_DIR.mkdir(parents=True, exist_ok=True)
        result = subprocess.run(
            ["grim", "-g", f"{x},{y} {width}x{height}", str(destination)],
            check=False,
            timeout=8,
            capture_output=True,
            text=True,
        )
    except (OSError, subprocess.TimeoutExpired):
        discard_preview({"address": address})
        return ""
    if result.returncode != 0 or not destination.is_file() or destination.stat().st_size == 0:
        try:
            destination.unlink(missing_ok=True)
        except OSError:
            pass
        return ""
    return destination.as_uri()


def discard_preview(item: dict) -> None:
    address = item.get("address")
    if isinstance(address, str) and address:
        try:
            preview_path(address).unlink(missing_ok=True)
        except OSError:
            pass


def clients_by_address() -> dict[str, dict]:
    try:
        clients = run_json("hyprctl", "-j", "clients")
    except (subprocess.CalledProcessError, subprocess.TimeoutExpired, OSError, json.JSONDecodeError):
        return {}

    if not isinstance(clients, list):
        return {}

    result = {}
    for client in clients:
        if isinstance(client, dict) and isinstance(client.get("address"), str):
            result[client["address"]] = client
    return result


def activewindow() -> dict | None:
    try:
        window = run_json("hyprctl", "-j", "activewindow")
    except (subprocess.CalledProcessError, subprocess.TimeoutExpired, OSError, json.JSONDecodeError):
        return None

    return window if isinstance(window, dict) else None


def activeworkspace() -> dict | None:
    try:
        workspace = run_json("hyprctl", "-j", "activeworkspace")
    except (subprocess.CalledProcessError, subprocess.TimeoutExpired, OSError, json.JSONDecodeError):
        return None

    return workspace if isinstance(workspace, dict) else None


def read_meminfo_kib() -> tuple[int, int]:
    mem_available = 0
    mem_total = 0

    try:
        with Path("/proc/meminfo").open(encoding="utf-8") as handle:
            for line in handle:
                if line.startswith("MemAvailable:"):
                    mem_available = int(line.split()[1])
                elif line.startswith("MemTotal:"):
                    mem_total = int(line.split()[1])
    except OSError:
        return 0, 0

    return mem_available, mem_total


def process_rss_kib(pid: int) -> int:
    try:
        with Path("/proc").joinpath(str(pid), "status").open(encoding="utf-8") as handle:
            for line in handle:
                if line.startswith("VmRSS:"):
                    return int(line.split()[1])
    except OSError:
        return 0

    return 0


def format_bytes(kib: int) -> str:
    value = kib * 1024
    units = ["B", "KiB", "MiB", "GiB", "TiB"]
    idx = 0
    while value >= 1024 and idx < len(units) - 1:
        value /= 1024
        idx += 1
    if idx == 0:
        return f"{int(value)} {units[idx]}"
    return f"{value:.1f} {units[idx]}"


def prune_stack(stack: list[dict], clients: dict[str, dict]) -> list[dict]:
    pruned = []
    for item in stack:
        address = item.get("address")
        client = clients.get(address)
        if not client:
            discard_preview(item)
            continue
        workspace = client.get("workspace") or {}
        if workspace.get("name") == SPECIAL_WORKSPACE:
            pruned.append(item)
        else:
            discard_preview(item)
    return pruned


def _current_stash_entries() -> list[dict]:
    clients = clients_by_address()
    original_stack = load_stack()
    stack = prune_stack(original_stack, clients)
    if stack != original_stack:
        save_stack(stack)

    entries = []
    for item in stack:
        client = clients.get(item.get("address"))
        if not client:
            continue
        try:
            pid = int(client.get("pid") or 0)
        except (TypeError, ValueError):
            pid = 0
        rss_kib = process_rss_kib(pid) if pid > 0 else 0
        entries.append(
            {
                "address": item.get("address", ""),
                "class": client.get("class") or item.get("class", ""),
                "title": client.get("title") or item.get("title", ""),
                "pid": pid,
                "rss_kib": rss_kib,
                "from_workspace": item.get("from_workspace", ""),
                "preview": preview_path(item["address"]).as_uri()
                    if item.get("address") and preview_path(item["address"]).is_file() else "",
            }
        )
    return entries


def current_stash_entries() -> list[dict]:
    with state_lock():
        return _current_stash_entries()


def client_in_workspace(address: str, workspace_name: str) -> bool:
    client = clients_by_address().get(address)
    return bool(client and (client.get("workspace") or {}).get("name") == workspace_name)


def wait_for_workspace(address: str, workspace_name: str) -> bool:
    deadline = time.monotonic() + DISPATCH_WAIT_SECONDS
    while time.monotonic() < deadline:
        if client_in_workspace(address, workspace_name):
            return True
        time.sleep(DISPATCH_POLL_SECONDS)
    return client_in_workspace(address, workspace_name)


def wait_for_client_absent(address: str) -> bool:
    deadline = time.monotonic() + DISPATCH_WAIT_SECONDS
    while time.monotonic() < deadline:
        if address not in clients_by_address():
            return True
        time.sleep(DISPATCH_POLL_SECONDS)
    return address not in clients_by_address()


def stash_workspace_visible() -> bool:
    try:
        monitors = run_json("hyprctl", "-j", "monitors")
    except (subprocess.CalledProcessError, subprocess.TimeoutExpired, OSError, json.JSONDecodeError):
        return False
    if not isinstance(monitors, list):
        return False
    focused = next((monitor for monitor in monitors if monitor.get("focused")), None)
    special = (focused or {}).get("specialWorkspace") or {}
    return special.get("name") == SPECIAL_WORKSPACE


def return_focus_to_main_workspace(workspace_name: str | None, exclude_address: str = "") -> None:
    """Hide the stash overlay and hand focus to a window that remains visible."""
    if stash_workspace_visible():
        try:
            run_dispatch("togglespecialworkspace", SPECIAL_WORKSPACE.removeprefix("special:"))
        except (subprocess.CalledProcessError, subprocess.TimeoutExpired, OSError):
            pass

    if not workspace_name:
        return

    candidates = [
        client for client in clients_by_address().values()
        if client.get("address") != exclude_address
        and ((client.get("workspace") or {}).get("name") == workspace_name)
    ]
    candidates.sort(key=lambda client: int(client.get("focusHistoryID", 2**31 - 1)))
    if candidates:
        address = candidates[0].get("address")
        if address:
            try:
                run_dispatch("focuswindow", f"address:{address}")
            except (subprocess.CalledProcessError, subprocess.TimeoutExpired, OSError):
                pass


def remove_address(stack: list[dict], address: str) -> list[dict]:
    for item in stack:
        if item.get("address") == address:
            discard_preview(item)
    return [item for item in stack if item.get("address") != address]


def stash_summary() -> dict:
    entries = current_stash_entries()
    used_kib = sum(entry["rss_kib"] for entry in entries)
    available_kib, total_kib = read_meminfo_kib()
    return {
        "entries": entries,
        "count": len(entries),
        "used_kib": used_kib,
        "used_text": format_bytes(used_kib),
        "available_kib": available_kib,
        "available_text": format_bytes(available_kib),
        "total_kib": total_kib,
        "total_text": format_bytes(total_kib),
    }


def tooltip_for_summary(summary: dict) -> str:
    lines = ["<b>Stash</b>"]
    entries = summary["entries"]

    if entries:
        for idx, entry in enumerate(entries[:8], start=1):
            title = html.escape(entry["title"] or entry["class"] or "Untitled")
            app_class = html.escape(entry["class"] or "app")
            lines.append(
                f"{idx}. <b>{title}</b> <span alpha='75%'>[{app_class}]</span> "
                f"<span alpha='65%'>({format_bytes(entry['rss_kib'])})</span>"
            )
        if len(entries) > 8:
            lines.append(f"… and {len(entries) - 8} more")
    else:
        lines.append("Empty")

    lines.append("")
    lines.append(
        f"<span alpha='80%'>Memory {summary['used_text']} / {summary['available_text']} available</span>"
    )
    lines.append(
        "<span alpha='70%'>LMB picker  MMB pop top  RMB clear all</span>"
    )
    return "\n".join(lines)


def waybar_payload() -> dict:
    summary = stash_summary()
    count = summary["count"]

    if count == 0:
        text = "󰛑"
        alt = "empty"
        css_class = "empty"
    else:
        text = f"󰛢 {count}"
        alt = "occupied"
        css_class = "occupied"

    return {
        "text": text,
        "alt": alt,
        "class": css_class,
        "tooltip": tooltip_for_summary(summary),
    }


def stash_window() -> int:
    with state_lock():
        window = activewindow()
        if not window:
            notify("Window stash", "Could not read the active Hyprland window.")
            return 1

        address = window.get("address")
        workspace = window.get("workspace") or {}
        workspace_name = workspace.get("name")

        if not address or not workspace_name:
            notify("Window stash", "No focused window is available to stash.")
            return 1

        if workspace_name == SPECIAL_WORKSPACE:
            notify("Window stash", "That window is already in the stash.")
            return 1

        stack = remove_address(load_stack(), address)
        preview_uri = capture_preview(window)

        # Exit fullscreen/maximize before stashing so the tiled layout restores.
        fs = window.get("fullscreen", 0)
        try:
            if fs == 2:
                run_dispatch("fullscreen", "0")
            elif fs == 1:
                run_dispatch("fullscreen", "1")
            run_dispatch("movetoworkspacesilent", f"{SPECIAL_WORKSPACE},address:{address}")
        except (subprocess.CalledProcessError, subprocess.TimeoutExpired, OSError):
            if client_in_workspace(address, SPECIAL_WORKSPACE):
                stack.insert(
                    0,
                    {
                        "address": address,
                        "class": window.get("class", ""),
                        "title": window.get("title", ""),
                        "from_workspace": workspace_name,
                        "preview": preview_uri,
                    },
                )
                save_stack(stack)
                refresh_waybar()
                return 0
            # The metadata is not written until the move is confirmed. Restore
            # the previous fullscreen state if the move failed after toggling it.
            if fs == 2:
                try:
                    run_dispatch("fullscreen", "0")
                except (subprocess.CalledProcessError, subprocess.TimeoutExpired, OSError):
                    pass
            elif fs == 1:
                try:
                    run_dispatch("fullscreen", "1")
                except (subprocess.CalledProcessError, subprocess.TimeoutExpired, OSError):
                    pass
            notify("Window stash", "Failed to move the focused window into the stash.")
            discard_preview({"address": address})
            return 1

        if not wait_for_workspace(address, SPECIAL_WORKSPACE):
            try:
                run_dispatch("movetoworkspacesilent", f"{workspace_name},address:{address}")
            except (subprocess.CalledProcessError, subprocess.TimeoutExpired, OSError):
                pass
            notify("Window stash", "Hyprland did not confirm the window move.")
            discard_preview({"address": address})
            return 1

        return_focus_to_main_workspace(workspace_name, exclude_address=address)

        stack.insert(
            0,
            {
                "address": address,
                "class": window.get("class", ""),
                "title": window.get("title", ""),
                "from_workspace": workspace_name,
                "preview": preview_uri,
            },
        )
        save_stack(stack)

    refresh_waybar()
    return 0


def pop_window_by_address(address: str) -> int:
    with state_lock():
        workspace = activeworkspace()
        if not workspace or not workspace.get("name"):
            notify("Window stash", "Could not read the active workspace.")
            return 1

        entries = _current_stash_entries()
        stack = load_stack()
        if not entries:
            save_stack([])
            notify("Window stash", "The stash is empty.")
            return 1

        entry = next((item for item in entries if item["address"] == address), None)
        if not entry:
            notify("Window stash", "That stashed window no longer exists.")
            return 1

        target_workspace = entry.get("from_workspace") or workspace["name"]
        title = entry.get("title") or entry.get("class") or "window"
        try:
            run_dispatch("movetoworkspacesilent", f"{target_workspace},address:{address}")
        except (subprocess.CalledProcessError, subprocess.TimeoutExpired, OSError):
            if client_in_workspace(address, target_workspace):
                save_stack(remove_address(stack, address))
                refresh_waybar()
                return 0
            notify("Window stash", f"Failed to restore {title}.")
            return 1

        if not wait_for_workspace(address, target_workspace):
            notify("Window stash", f"Hyprland did not confirm restoring {title}.")
            return 1
        return_focus_to_main_workspace(workspace.get("name"), exclude_address=address)
        save_stack(remove_address(stack, address))

    refresh_waybar()
    return 0


def pop_window() -> int:
    with state_lock():
        entries = _current_stash_entries()
        if not entries:
            save_stack([])
            notify("Window stash", "The stash is empty.")
            return 1
        address = entries[0]["address"]
    return pop_window_by_address(address)


def close_window_by_address(address: str) -> int:
    with state_lock():
        entries = _current_stash_entries()
        stack = load_stack()
        entry = next((item for item in entries if item["address"] == address), None)
        if not entry:
            notify("Window stash", "That stashed window no longer exists.")
            return 1

        title = entry.get("title") or entry.get("class") or "window"
        try:
            run_dispatch("closewindow", f"address:{address}")
        except (subprocess.CalledProcessError, subprocess.TimeoutExpired, OSError):
            if wait_for_client_absent(address):
                save_stack(remove_address(stack, address))
                refresh_waybar()
                return 0
            notify("Window stash", f"Failed to close {title}.")
            return 1
        if not wait_for_client_absent(address):
            notify("Window stash", f"Hyprland did not confirm closing {title}.")
            return 1

        save_stack(remove_address(stack, address))

    refresh_waybar()
    return 0


def clear_stash() -> int:
    with state_lock():
        entries = _current_stash_entries()
        stack = load_stack()
        if not entries:
            save_stack([])
            return 0

        failures = 0
        closed = 0
        for entry in entries:
            address = entry["address"]
            try:
                run_dispatch("closewindow", f"address:{address}")
            except (subprocess.CalledProcessError, subprocess.TimeoutExpired, OSError):
                if wait_for_client_absent(address):
                    stack = remove_address(stack, address)
                    closed += 1
                else:
                    failures += 1
                continue
            if wait_for_client_absent(address):
                stack = remove_address(stack, address)
                closed += 1
            else:
                failures += 1
        save_stack(stack)

    refresh_waybar()
    if failures:
        notify("Window stash", f"Closed {closed}; kept {failures} failed windows in the stash.")
        return 1

    notify("Window stash", f"Cleared {closed} stashed windows.")
    return 0


def terminate_active_window() -> int:
    with state_lock():
        window = activewindow()
        if not window:
            notify("Window terminate", "Could not read the active Hyprland window.")
            return 1

        address = window.get("address")
        try:
            pid = int(window.get("pid") or 0)
        except (TypeError, ValueError):
            pid = 0
        title = window.get("title") or window.get("class") or "window"

        if not address or pid <= 1:
            notify("Window terminate", "The focused window has no safe process target.")
            return 1
        if not terminate_process_tree(pid):
            notify("Window terminate", f"Refused or failed to terminate {title}.")
            return 1

        save_stack(remove_address(load_stack(), address))

    refresh_waybar()
    notify("Window terminate", f"Terminated {title} and its child processes.")
    return 0


def print_json(data: dict) -> int:
    print(json.dumps(data, ensure_ascii=True))
    return 0


def main() -> int:
    if len(sys.argv) < 2:
        print(
            "usage: window_stash.py "
            "[stash|pop|pop-address ADDRESS|close-address ADDRESS|clear|terminate|summary-json|waybar-json]",
            file=sys.stderr,
        )
        return 2

    command = sys.argv[1]
    if command == "stash":
        return stash_window()
    if command == "pop":
        return pop_window()
    if command == "pop-address" and len(sys.argv) == 3:
        return pop_window_by_address(sys.argv[2])
    if command == "close-address" and len(sys.argv) == 3:
        return close_window_by_address(sys.argv[2])
    if command == "clear":
        return clear_stash()
    if command == "terminate":
        return terminate_active_window()
    if command == "summary-json":
        return print_json(stash_summary())
    if command == "waybar-json":
        return print_json(waybar_payload())

    print(
        "usage: window_stash.py "
        "[stash|pop|pop-address ADDRESS|close-address ADDRESS|clear|terminate|summary-json|waybar-json]",
        file=sys.stderr,
    )
    return 2


if __name__ == "__main__":
    raise SystemExit(main())
