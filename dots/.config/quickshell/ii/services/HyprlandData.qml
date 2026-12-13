pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland

/**
 * Provides access to some Hyprland data not available in Quickshell.Hyprland.
 */
Singleton {
    id: root
    property var windowList: []
    property var addresses: []
    property var windowByAddress: ({})
    property var workspaces: []
    property var workspaceIds: []
    property var workspaceById: ({})
    property var activeWorkspace: null
    property var monitors: []
    property var layers: ({})

    // Convenient stuff

    function toplevelsForWorkspace(workspace) {
        return ToplevelManager.toplevels.values.filter(toplevel => {
            const address = `0x${toplevel.HyprlandToplevel?.address}`;
            var win = HyprlandData.windowByAddress[address];
            return win?.workspace?.id === workspace;
        })
    }

    function hyprlandClientsForWorkspace(workspace) {
        return root.windowList.filter(win => win.workspace.id === workspace);
    }

    function clientForToplevel(toplevel) {
        if (!toplevel || !toplevel.HyprlandToplevel) {
            return null;
        }
        const address = `0x${toplevel?.HyprlandToplevel?.address}`;
        return root.windowByAddress[address];
    }

    // Internals
    property var _pending: ({})
    property var _inFlightKeys: []
    property var _lastRaw: ({})

    function _schedule(keys, immediate = false) {
        for (let i = 0; i < keys.length; ++i) {
            _pending[keys[i]] = true;
        }
        if (immediate) {
            flushTimer.stop();
            _flush();
        } else {
            flushTimer.restart();
        }
    }

    function _splitJsonDocuments(text) {
        const docs = [];
        let depth = 0;
        let inString = false;
        let escape = false;
        let start = -1;

        for (let i = 0; i < text.length; ++i) {
            const ch = text[i];
            if (inString) {
                if (escape) {
                    escape = false;
                } else if (ch === "\\") {
                    escape = true;
                } else if (ch === "\"") {
                    inString = false;
                }
                continue;
            }
            if (ch === "\"") {
                inString = true;
            } else if (ch === "{" || ch === "[") {
                if (depth === 0)
                    start = i;
                depth++;
            } else if (ch === "}" || ch === "]") {
                depth--;
                if (depth === 0 && start !== -1) {
                    docs.push(text.slice(start, i + 1));
                    start = -1;
                }
            }
        }
        return docs;
    }

    function _applyResult(key, raw) {
        if (root._lastRaw[key] === raw)
            return;

        let parsed;
        try {
            parsed = JSON.parse(raw);
        } catch (e) {
            console.warn("[HyprlandData] Failed to parse", key, ":", e);
            return;
        }
        root._lastRaw[key] = raw;

        if (key === "clients") {
            root.windowList = parsed;
            const tempWinByAddress = {};
            const addrs = new Array(parsed.length);
            for (let i = 0; i < parsed.length; ++i) {
                const win = parsed[i];
                tempWinByAddress[win.address] = win;
                addrs[i] = win.address;
            }
            root.windowByAddress = tempWinByAddress;
            root.addresses = addrs;
        } else if (key === "monitors") {
            root.monitors = parsed;
        } else if (key === "layers") {
            root.layers = parsed;
        } else if (key === "workspaces") {
            // Filter out invalid workspace ids (e.g. lock-screen temp workspace 2147483647 - N)
            const filtered = parsed.filter(ws => ws.id >= 1 && ws.id <= 100);
            const tempWorkspaceById = {};
            const ids = new Array(filtered.length);
            for (let i = 0; i < filtered.length; ++i) {
                const ws = filtered[i];
                tempWorkspaceById[ws.id] = ws;
                ids[i] = ws.id;
            }
            root.workspaces = filtered;
            root.workspaceById = tempWorkspaceById;
            root.workspaceIds = ids;
        } else if (key === "activeworkspace") {
            root.activeWorkspace = parsed;
        }
    }

    function _flush() {
        if (batchProc.running)
            return;
        const keys = Object.keys(_pending);
        if (keys.length === 0)
            return;
        _pending = {};
        _inFlightKeys = keys;
        batchProc.command = ["hyprctl", "--batch", keys.map(k => `j/${k}`).join(";")];
        batchProc.running = true;
    }

    function updateWindowList() {
        _schedule(["clients"]);
    }

    function updateLayers(immediate = false) {
        _schedule(["layers"], immediate);
    }

    function updateMonitors() {
        _schedule(["monitors"]);
    }

    function updateWorkspaces() {
        _schedule(["workspaces", "activeworkspace"]);
    }

    function updateAll(immediate = false) {
        _schedule(["clients", "monitors", "layers", "workspaces", "activeworkspace"], immediate);
    }

    function biggestWindowForWorkspace(workspaceId) {
        let maxWin = null;
        let maxArea = -1;
        const list = root.windowList;
        for (let i = 0; i < list.length; ++i) {
            const win = list[i];
            if (win?.workspace?.id != workspaceId)
                continue;
            const winArea = (win?.size?.[0] ?? 0) * (win?.size?.[1] ?? 0);
            if (winArea > maxArea) {
                maxArea = winArea;
                maxWin = win;
            }
        }
        return maxWin;
    }

    Component.onCompleted: {
        updateAll(true);
    }

    Timer {
        id: flushTimer
        interval: 40
        repeat: false
        onTriggered: root._flush()
    }

    Connections {
        target: Hyprland

        function onRawEvent(event) {
            const name = event.name;
            // Ignore non-structural events and v1 duplicates that always fire alongside v2
            switch (name) {
            case "openlayer":
            case "closelayer":
            case "screencast":
            case "submap":
            case "activelayout":
            case "bell":
            case "ignoregrouplock":
            case "lockgroups":
            case "windowtitle":
            case "activewindow":
            case "workspace":
            case "focusedmon":
            case "movewindow":
            case "createworkspace":
            case "destroyworkspace":
            case "moveworkspace":
            case "monitoradded":
            case "monitorremoved":
            case "activespecial":
                return;
            case "windowtitlev2":
            case "activewindowv2":
            case "changefloatingmode":
            case "fullscreen":
            case "pin":
            case "urgent":
            case "minimized":
            case "moveintogroup":
            case "moveoutofgroup":
            case "togglegroup":
            case "changegroupactive":
                root._schedule(["clients"]);
                return;
            case "openwindow":
            case "closewindow":
            case "movewindowv2":
                root._schedule(["clients", "workspaces", "activeworkspace"]);
                return;
            case "workspacev2":
            case "focusedmonv2":
            case "createworkspacev2":
            case "destroyworkspacev2":
            case "moveworkspacev2":
            case "renameworkspace":
            case "activespecialv2":
                root._schedule(["workspaces", "activeworkspace", "monitors"]);
                return;
            case "monitoraddedv2":
            case "monitorremovedv2":
            case "configreloaded":
                root.updateAll();
                return;
            default:
                root._schedule(["clients", "monitors", "workspaces", "activeworkspace"]);
                return;
            }
        }
    }

    Process {
        id: batchProc
        stdout: StdioCollector {
            id: batchCollector
            onStreamFinished: {
                const keys = root._inFlightKeys;
                const docs = root._splitJsonDocuments(batchCollector.text);
                if (docs.length !== keys.length) {
                    console.warn("[HyprlandData] Batch response count mismatch:", docs.length, "expected", keys.length);
                    return;
                }
                for (let i = 0; i < keys.length; ++i) {
                    root._applyResult(keys[i], docs[i]);
                }
            }
        }
        onExited: {
            if (Object.keys(root._pending).length > 0) {
                flushTimer.restart();
            }
        }
    }
}
