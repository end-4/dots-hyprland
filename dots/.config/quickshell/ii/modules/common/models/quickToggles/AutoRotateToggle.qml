import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.modules.common.functions
import qs.services

// Screen auto-rotation (convertibles / tablets). The daemon (hypr/hyprland/scripts/autorotate.py) always runs;
// this only switches whether it follows the sensor ("off" freezes the current orientation).
QuickToggleModel {
    id: root
    readonly property string script: FileUtils.trimFileProtocol(`${Directories.config}/hypr/hyprland/scripts/autorotate.py`)

    name: Translation.tr("Auto-rotate")
    toggled: true
    icon: "screen_rotation"
    tooltipText: Translation.tr("Rotate the screen with the device")

    mainAction: () => {
        root.toggled = !root.toggled
        Quickshell.execDetached([root.script, root.toggled ? "on" : "off"])
    }

    Process {
        id: fetchActiveState
        running: true
        command: [root.script, "status"]
        stdout: StdioCollector {
            id: stateCollector
            onStreamFinished: root.toggled = stateCollector.text.trim() !== "off"
        }
    }
}
