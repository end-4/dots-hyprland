pragma ComponentBehavior: Bound

import qs
import qs.modules.common
import qs.modules.common.functions
import QtQuick
import Quickshell
import Quickshell.Io

Item {
    id: root

    readonly property int barCount: 108
    readonly property int maxBarHeight: 260
    readonly property int barSpacing: 8
    readonly property real barWidth: Math.max(4, (width - (barCount - 1) * barSpacing) / barCount)
    readonly property real smoothing: 0.45
    readonly property string configPath: FileUtils.trimFileProtocol(Directories.scriptPath) + "/cava/desktop_raw_output_config.txt"

    property bool audioActive: false
    property bool userHidden: false
    property real bassLevel: 0
    property bool _isSilent: true
    property var _levels: []

    property real hideProgress: root.userHidden ? 1.0 : 0.0
    Behavior on hideProgress {
        NumberAnimation {
            duration: root.userHidden ? 480 : 650
            easing.type: Easing.BezierSpline
            easing.bezierCurve: [0.08, 0.96, 0.18, 1.0, 1.0, 1.0]
        }
    }

    anchors {
        left: parent.left
        right: parent.right
        leftMargin: 0
        rightMargin: 0
        bottom: parent.bottom
        bottomMargin: 0
    }
    height: maxBarHeight
    visible: opacity > 0.005 && root.hideProgress < 0.995
    opacity: root.audioActive ? 0.85 : 0.0

    Behavior on opacity {
        NumberAnimation {
            duration: root.audioActive ? 220 : 500
            easing.type: Easing.OutCubic
        }
    }

    Component.onCompleted: {
        const arr = new Array(root.barCount);
        for (let i = 0; i < root.barCount; ++i)
            arr[i] = 0;
        root._levels = arr;
    }

    Row {
        id: barsRow
        anchors {
            horizontalCenter: parent.horizontalCenter
            bottom: parent.bottom
        }
        spacing: root.barSpacing
        height: root.maxBarHeight
        opacity: 1.0 - root.hideProgress
        transform: Translate {
            y: root.maxBarHeight * 0.45 * root.hideProgress
        }

        Repeater {
            id: barsRepeater
            model: root.barCount

            delegate: Rectangle {
                required property int index
                width: root.barWidth
                height: 2
                radius: root.barWidth / 2
                anchors.bottom: parent.bottom
                color: Appearance.colors.colPrimary
                opacity: 0.72 + 0.28 * (1.0 - Math.abs((index / Math.max(1, root.barCount - 1)) - 0.5) * 1.4)
            }
        }
    }

    Process {
        id: cavaProc
        running: true
        command: ["cava", "-p", root.configPath]

        stdout: SplitParser {
            onRead: data => {
                const parts = data.split(";");
                const levels = root._levels;
                const count = Math.min(root.barCount, parts.length);
                const alpha = root.smoothing;
                let maxLevel = 0;

                for (let i = 0; i < count; ++i) {
                    const s = parts[i].trim();
                    const raw = s.length > 0 ? parseFloat(s) : 0;
                    const target = isNaN(raw) ? 0 : Math.max(0, Math.min(1, raw / 1000.0));
                    const prev = levels[i] || 0;
                    let val = prev + (target - prev) * alpha;
                    if (val < 0.004)
                        val = 0;
                    levels[i] = val;
                    if (val > maxLevel)
                        maxLevel = val;
                }

                // Zero scenegraph writes while staying silent
                if (maxLevel === 0 && root._isSilent) {
                    if (root.bassLevel !== 0)
                        root.bassLevel = 0;
                    return;
                }

                root._isSilent = (maxLevel === 0);
                root.audioActive = maxLevel > 0.01;

                // Skip bass smoothing and 108 scenegraph height writes when hidden
                if (!root.visible)
                    return;

                // Compute smooth bass level from lowest 12 frequency bars
                const bassCount = Math.min(12, count);
                let bassSum = 0;
                for (let i = 0; i < bassCount; ++i)
                    bassSum += levels[i];
                const rawBass = bassCount > 0 ? bassSum / bassCount : 0;
                const bassAttack = rawBass > root.bassLevel ? 0.55 : 0.22;
                const nextBass = root.bassLevel + (rawBass - root.bassLevel) * bassAttack;
                root.bassLevel = nextBass < 0.005 ? 0 : Math.min(1, nextBass);

                for (let i = 0; i < count; ++i) {
                    const item = barsRepeater.itemAt(i);
                    if (item)
                        item.height = Math.max(2, levels[i] * root.maxBarHeight);
                }
            }
        }
    }
}
