pragma Singleton

import qs.services
import qs.modules.common
import QtQuick
import Quickshell
import Quickshell.Io

/*
 * Dotfiles (dots-hyprland) update checker.
 *
 * Runs scripts/dots-update.sh, which compares the installed checkout against
 * upstream main and prints a JSON summary. The periodic check is opt-in
 * (Config.options.dotsUpdate.enableCheck) and only runs while the shell is up;
 * nothing is ever installed without the user confirming in the update terminal.
 */
Singleton {
    id: root

    readonly property string scriptPath: `${Directories.scriptPath}/dots-update.sh`
    readonly property bool checking: checkProc.running
    readonly property bool hasUpdates: !!(info && info.ok && info.updates)
    readonly property bool offline: !!(info && info.ok && info.offline)

    property var info: null        // parsed JSON from `dots-update.sh check`
    property string error: ""
    property string notifiedSha: "" // avoid notifying twice about the same upstream commit

    function load() {} // the Timer below starts the check once Config is ready

    function check() {
        if (checkProc.running)
            return;
        error = "";
        checkProc.running = true;
    }

    function update() {
        Quickshell.execDetached(["bash", scriptPath, "update"]);
    }

    function notifyIfNeeded() {
        if (!root.hasUpdates)
            return;
        const sha = (root.info.upstream && root.info.upstream.sha) || "";
        if (sha.length === 0 || sha === root.notifiedSha)
            return;
        root.notifiedSha = sha;
        Quickshell.execDetached([
            "notify-send", "-a", "illogical-impulse", "-i", "illogical-impulse",
            Translation.tr("Dotfiles: %1 new commit(s) available").arg(root.info.behind),
            Translation.tr("Update from Settings → About")
        ]);
    }

    Timer {
        interval: Config.options.dotsUpdate.checkIntervalHours * 3600 * 1000
        repeat: true
        triggeredOnStart: true // check once the shell is up, then on every interval
        running: Config.ready && Config.options.dotsUpdate.enableCheck
        onTriggered: root.check()
    }

    Process {
        id: checkProc
        command: ["bash", root.scriptPath, "check"]
        stdout: StdioCollector {
            onStreamFinished: {
                const trimmed = text.trim();
                if (trimmed.length === 0) {
                    root.error = Translation.tr("The update checker returned nothing");
                    return;
                }
                try {
                    root.info = JSON.parse(trimmed);
                    root.notifyIfNeeded();
                } catch (e) {
                    root.error = e.toString();
                }
            }
        }
        stderr: StdioCollector {
            onStreamFinished: {
                const trimmed = text.trim();
                if (trimmed.length > 0)
                    console.log(`[DotsUpdate] ${trimmed}`);
            }
        }
    }
}
