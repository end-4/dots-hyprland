pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs
import qs.modules.common
import qs.modules.common.functions

Singleton {
    id: root

    property var lines: []
    property bool isSynced: false
    property bool hasLyrics: lines.length > 0
    property bool isLoading: false
    property bool isInstrumental: status === "instrumental"
    property int currentIndex: -1
    property bool openingLinePending: false
    property string status: "idle" // idle | loading | synced | plain | instrumental | not_found
    property bool lyricsHidden: false
    property string _lastTrackKey: ""

    readonly property string scriptPath: FileUtils.trimFileProtocol(Directories.scriptPath) + "/lyrics/fetch_lyrics.py"

    readonly property var player: {
        const ap = MprisController.activePlayer;
        if (ap && MprisController.isRealPlayer(ap)) return ap;
        return MprisController.players.length > 0 ? MprisController.players[0] : ap;
    }

    readonly property string activeTitle: root.player?.trackTitle ?? ""
    readonly property string activeArtist: root.player?.trackArtist ?? ""
    readonly property string activeAlbum: root.player?.trackAlbum ?? ""
    readonly property real activeLength: root.player?.length ?? 0

    function _makeTrackKey() {
        return `${root.activeTitle.trim()}|${root.activeArtist.trim()}`;
    }

    function refresh(force = false) {
        if (!root.player || root.activeTitle.trim().length === 0) {
            root._lastTrackKey = "";
            root.lines = [];
            root.isSynced = false;
            root.currentIndex = -1;
            root.openingLinePending = false;
            root.isLoading = false;
            root.status = "idle";
            return;
        }

        const key = root._makeTrackKey();
        if (!force && key === root._lastTrackKey)
            return;

        root._lastTrackKey = key;
        root.lines = [];
        root.isSynced = false;
        root.currentIndex = -1;
        root.openingLinePending = false;
        root.isLoading = true;
        root.status = "loading";

        fetchProc.running = false;
        fetchProc.command = [
            "python3",
            root.scriptPath,
            root.activeTitle,
            root.activeArtist,
            root.activeAlbum,
            root.activeLength > 0 ? String(root.activeLength) : "0"
        ];
        fetchProc.running = true;
    }

    function updatePosition() {
        if (!root.isSynced || root.lines.length === 0 || !root.player) {
            return;
        }
        const pos = root.player.position ?? 0;
        root.openingLinePending = root.lines[0].time > pos;
        let idx = -1;
        for (let i = 0; i < root.lines.length; ++i) {
            if (root.lines[i].time <= pos + 0.15) {
                idx = i;
            } else {
                break;
            }
        }
        // Keep the opening lyric selected during the instrumental lead-in.
        // Without this clamp, currentIndex is -1 while the list view visually
        // clamps to row 0, leaving row 0 styled as inactive.
        if (idx < 0 && root.lines.length > 0)
            idx = 0;
        if (idx !== root.currentIndex) {
            root.currentIndex = idx;
        }
    }

    onActiveTitleChanged: debounceTimer.restart()
    onActiveArtistChanged: debounceTimer.restart()

    Component.onCompleted: {
        if (root.player) {
            root.refresh(true);
        }
    }

    Connections {
        target: MprisController
        function onTrackChanged() {
            debounceTimer.restart();
        }
        function onActivePlayerChanged() {
            debounceTimer.restart();
        }
    }

    Timer {
        id: debounceTimer
        interval: 450
        repeat: false
        onTriggered: root.refresh(false)
    }

    Timer {
        id: syncTimer
        interval: 150
        repeat: true
        running: root.isSynced && root.lines.length > 0 && MprisController.isPlaying
        onTriggered: root.updatePosition()
    }

    Process {
        id: fetchProc
        onExited: exitCode => {
            if (root.isLoading && exitCode !== 0) {
                root.isLoading = false;
                root.status = "not_found";
                root.isSynced = false;
                root.lines = [];
                root.currentIndex = -1;
            }
        }
        stdout: StdioCollector {
            id: outputCollector
            onStreamFinished: {
                root.isLoading = false;
                try {
                    const data = JSON.parse(outputCollector.text);
                    const fetchedStatus = data.status ?? "not_found";
                    const fetchedLines = Array.isArray(data.lines) ? data.lines : [];
                    root.status = fetchedStatus;
                    root.isSynced = Boolean(data.synced) && fetchedLines.length > 0;
                    root.lines = fetchedLines;
                    if (root.isSynced) {
                        root.updatePosition();
                    } else {
                        root.currentIndex = fetchedLines.length > 0 ? 0 : -1;
                    }
                } catch (e) {
                    root.status = "not_found";
                    root.isSynced = false;
                    root.lines = [];
                    root.currentIndex = -1;
                }
            }
        }
    }
}
