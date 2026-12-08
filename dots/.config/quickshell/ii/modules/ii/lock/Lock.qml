pragma ComponentBehavior: Bound
import qs
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.panels.lock
import QtQuick
import Quickshell
import Quickshell.Hyprland

LockScreen {
    id: root

    // Locking parks each monitor on workspace (maxWorkspaceId - ws). The original id is recovered from
    // the parked id itself instead of from saved state, and the check re-runs whenever monitors change
    // while unlocked: a suspend/resume can re-create the screens and leave a monitor parked after the
    // one-shot restore, and Super+N would then keep creating workspaces next to the parked id.
    readonly property int maxWorkspaceId: 2147483647
    readonly property int parkedWorkspaceRange: 1000

    function restoreParkedWorkspaces() {
        if (GlobalStates.screenLocked) return;
        var batch = ""
        for (const monitor of HyprlandData.monitors) {
            const wsId = monitor.activeWorkspace?.id ?? 0
            if (wsId <= root.maxWorkspaceId - root.parkedWorkspaceRange) continue;
            batch += `hyprctl dispatch 'hl.dsp.focus({monitor="${monitor.name}"})'; hyprctl dispatch 'hl.dsp.focus({workspace=${root.maxWorkspaceId - wsId}})';`
        }
        if (batch.length > 0) {
            Quickshell.execDetached(["bash", "-c", batch])
        }
    }

    Timer {
        id: restoreTimer
        interval: 150
        repeat: false
        onTriggered: root.restoreParkedWorkspaces()
    }

    Connections {
        target: HyprlandData
        function onMonitorsChanged() {
            restoreTimer.restart()
        }
    }

    lockSurface: LockSurface {
        context: root.context
    }

    // Single batch for lock and unlock so we don't race multiple hyprctl calls
    Connections {
        target: GlobalStates
        function onScreenLockedChanged() {
            if (GlobalStates.screenLocked) {
                // Lock: move every monitor to its parked workspace in one batch
                var batch = "keyword animation workspaces,1,7,menu_decel,slidevert; "
                for (var i = 0; i < Quickshell.screens.length; ++i) {
                    var mon = Quickshell.screens[i].name
                    var mData = HyprlandData.monitors.find(m => m.name === mon)
                    if (mData?.activeWorkspace == undefined) {
                        return;
                    }
                    var ws = (mData?.activeWorkspace?.id ?? 1)
                    batch += `hyprctl dispatch 'hl.dsp.focus({monitor="${mon}"})'; hyprctl dispatch 'hl.dsp.focus({workspace=${root.maxWorkspaceId - ws}})';`
                }
                Quickshell.execDetached(["bash", "-c", batch])
            } else {
                restoreTimer.start()
            }
        }
    }

    // Push everything down (visual only; workspace switch is in Connections above)
    Variants {
        model: Quickshell.screens
        delegate: Scope {
            required property ShellScreen modelData
            property bool shouldPush: GlobalStates.screenLocked
            property string targetMonitorName: modelData.name
            property int verticalMovementDistance: modelData.height
            property int horizontalSqueeze: modelData.width * 0.2
        }
    }
}
