pragma Singleton
import qs.modules.common
import QtQuick
import Quickshell
import Quickshell.Io

/**
 * A nice wrapper for date and time strings.
 */
Singleton {
    id: root

    property bool inhibit: false

    function restoreInhibit() {
        if (Persistent.ready && !Persistent.isNewHyprlandInstance)
            root.inhibit = Persistent.states.idle.inhibit;
        else if (Persistent.ready)
            Persistent.states.idle.inhibit = root.inhibit;
    }

    Component.onCompleted: restoreInhibit()

    Connections {
        target: Persistent
        function onReadyChanged() { root.restoreInhibit(); }
    }

    function toggleInhibit(active = null) {
        if (active !== null) {
            root.inhibit = active;
        } else {
            root.inhibit = !root.inhibit;
        }
        Persistent.states.idle.inhibit = root.inhibit;
    }

    Process {
        // EOF releases the idle inhibitor even if Quickshell exits unexpectedly.
        command: ["sh", "-c", "exec \"$(command -v systemd-inhibit || command -v elogind-inhibit)\" --what=idle --who=Quickshell --why='Keep system awake' --mode=block cat"]
        running: root.inhibit
        stdinEnabled: true
        onExited: (code, status) => {
            if (root.inhibit) {
                console.warn("Keep system awake inhibitor exited:", code, status);
                root.toggleInhibit(false);
            }
        }
    }
}
