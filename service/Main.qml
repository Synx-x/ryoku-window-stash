pragma ComponentBehavior: Bound

import QtQuick
import Quickshell.Io

Item {
    id: svc
    property var pluginApi
    readonly property var settings: pluginApi ? pluginApi.pluginSettings : null
    property var entries: []
    property string error: ""
    property bool busy: false
    readonly property int count: entries.length

    function run(action, address) {
        if (svc.busy || !svc.pluginApi) return;
        svc.busy = true;
        worker.command = ["python3", svc.pluginApi.pluginDir + "/bin/stash.py", action];
        if (address) worker.command.push(address);
        worker.running = true;
    }
    function refresh() { svc.run("list"); }
    function restore(address) { svc.run("restore", address); }
    function closeWindow(address) { svc.run("close", address); }
    function restoreLatest() { svc.run("restore-latest"); }

    Process {
        id: worker
        stdout: StdioCollector { id: output }
        stderr: StdioCollector { id: errors }
        onExited: function(code) {
            const action = worker.command.length > 2 ? worker.command[2] : "";
            const raw = output.text || errors.text || "";
            svc.busy = false;
            if (action !== "list" && code === 0) {
                svc.error = "";
                svc.refresh();
            } else if (code === 0) {
                try { const result = JSON.parse(raw); svc.entries = result.entries || []; svc.error = ""; }
                catch (e) { svc.error = "Could not read stash state"; }
                if (action !== "list") svc.refresh();
            } else {
                svc.error = raw.trim() || "Stash command failed";
                if (action !== "list") svc.refresh();
            }
        }
    }
    Component.onCompleted: svc.refresh()
    Timer { interval: 2500; running: true; repeat: true; onTriggered: if (!svc.busy) svc.refresh() }
}
