pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Qt5Compat.GraphicalEffects
import Quickshell
import qs
import qs.services
import qs.modules.common
import qs.modules.common.functions as CF
import qs.modules.common.widgets

Item {
    id: root

    // Kept optional for compatibility with Background.qml
    property real bassLevel: 0
    property color textColor: Appearance.colors.colOnLayer0
    property bool dominantColorIsDark: true
    property bool hideWhenIdle: false
    property bool forceNoLyrics: false
    property bool userHidden: false
    property int lyricFontSize: 46

    // Normalized hide/show animation driver (0 = shown, 1 = hidden)
    property real hideProgress: root.userHidden ? 1.0 : 0.0
    Behavior on hideProgress {
        NumberAnimation {
            duration: root.userHidden ? 520 : 680
            easing.type: Easing.BezierSpline
            easing.bezierCurve: root.easeSwift
        }
    }

    readonly property var player: {
        const ap = MprisController.activePlayer;
        if (ap && MprisController.isRealPlayer(ap)) return ap;
        return MprisController.players.length > 0 ? MprisController.players[0] : ap;
    }
    readonly property bool hasPlayer: player !== null && (player.trackTitle ?? "").trim().length > 0
    readonly property bool isPlaying: MprisController.isPlaying
    readonly property string artUrl: player?.trackArtUrl ?? ""
    readonly property string trackTitle: (player?.trackTitle ?? "").trim()
    readonly property string trackArtist: (player?.trackArtist ?? "").trim()
    readonly property bool canSeek: Boolean(player?.canSeek)
    readonly property real trackLength: Math.max(0, player?.length ?? 0)
    property real currentPosition: 0
    readonly property bool lyricsHidden: LyricsService.lyricsHidden

    // Panel layout state:
    // - Moves & morphs to horizontal top-center card when nothing is playing,
    //   when user hides lyrics, or when lyrics are confirmed unavailable
    //   ("not_found" or "instrumental") — never during "idle" or "loading".
    readonly property bool panelAtTopCenter: root.forceNoLyrics
        || !root.hasPlayer
        || root.lyricsHidden
        || (!LyricsService.hasLyrics
            && (LyricsService.status === "not_found" || LyricsService.status === "instrumental"))

    // Single normalized morph factor driving position, size, radius, and
    // vertical ↔ horizontal layout crossfade in lockstep at vsync refresh rate.
    property bool _snapMorph: false
    property real morph: root.panelAtTopCenter ? 1.0 : 0.0
    Behavior on morph {
        enabled: !root._snapMorph
        NumberAnimation {
            duration: 1450
            easing.type: Easing.BezierSpline
            easing.bezierCurve: root.easeSwift
        }
    }
    readonly property bool isMorphing: root.morph > 0.002 && root.morph < 0.998

    // Subtle compact idle pill driver (0 = active player card, 1 = idle sleeping-cat pill)
    readonly property bool isIdle: !root.hasPlayer
    property real idleMorph: root.isIdle ? 1.0 : 0.0
    Behavior on idleMorph {
        NumberAnimation {
            duration: 1200
            easing.type: Easing.BezierSpline
            easing.bezierCurve: root.easeSwift
        }
    }

    function triggerMorphFrom(startValue) {
        root._snapMorph = true;
        root.morph = startValue;
        Qt.callLater(() => {
            root._snapMorph = false;
            root.morph = Qt.binding(() => root.panelAtTopCenter ? 1.0 : 0.0);
        });
    }

    Component.onCompleted: {
        // Lock screen instance mounts fresh on lock: morph smoothly from lyric mode
        // into the horizontal top-center bar when lyrics were active.
        if (root.forceNoLyrics && root.hasPlayer && LyricsService.hasLyrics && !root.lyricsHidden) {
            root.triggerMorphFrom(0.0);
        }
    }

    Connections {
        target: GlobalStates
        function onScreenLockedChanged() {
            if (!root.hasPlayer || !LyricsService.hasLyrics || root.lyricsHidden)
                return;
            if (!GlobalStates.screenLocked && !root.forceNoLyrics) {
                // Unlocking onto desktop: morph smoothly back from top-center to lyric mode
                root.triggerMorphFrom(1.0);
            } else if (GlobalStates.screenLocked && root.forceNoLyrics) {
                // Locking with reused instance: morph smoothly from lyric mode to top-center
                root.triggerMorphFrom(0.0);
            }
        }
    }

    function lerp(a, b, t) {
        return a + (b - a) * t;
    }

    function seekBySeconds(delta) {
        if (!root.canSeek || !root.player) return;
        if (typeof root.player.seek === "function") {
            root.player.seek(delta);
            root.currentPosition = Math.max(0, (root.player.position ?? root.currentPosition) + delta);
        } else if (root.trackLength > 0) {
            const target = Math.max(0, Math.min(root.trackLength, (root.player.position ?? root.currentPosition) + delta));
            root.currentPosition = target;
            root.player.position = target;
        }
        LyricsService.updatePosition();
    }

    Timer {
        interval: 500
        repeat: true
        running: root.visible && root.hasPlayer && root.isPlaying && !root.userHidden
        onTriggered: {
            if (root.player) {
                root.currentPosition = Math.max(0, root.player.position ?? 0);
            }
        }
    }

    onPlayerChanged: {
        root.currentPosition = root.player ? Math.max(0, root.player.position ?? 0) : 0;
    }

    // Material You palette — solid active color surface with guaranteed contrast pair
    readonly property color inkPrimary: Appearance.colors.colOnLayer0
    readonly property color accent: Appearance.colors.colPrimary
    readonly property color accentBright: CF.ColorUtils.mix(accent, Qt.rgba(1, 1, 1, 1), 0.50)
    readonly property color onAccent: Appearance.colors.colOnPrimary

    // Weighty exponential deceleration inertia (no overshoot), vsync-locked
    readonly property var easeSwift: [0.08, 0.96, 0.18, 1.0, 1.0, 1.0]
    readonly property var easeOut: [0.22, 1.0, 0.36, 1.0, 1.0, 1.0]

    anchors {
        left: parent.left
        right: parent.right
        verticalCenter: parent.verticalCenter
        verticalCenterOffset: 20
        leftMargin: 48
        rightMargin: 64
    }
    height: 400

    visible: opacity > 0.005
    opacity: (root.hideWhenIdle && !root.hasPlayer) ? 0.0 : 1.0
    enabled: opacity > 0.01 && !root.userHidden && root.hideProgress < 0.05

    Behavior on opacity {
        NumberAnimation {
            duration: 380
            easing.type: Easing.BezierSpline
            easing.bezierCurve: root.easeOut
        }
    }

    Item {
        anchors.fill: parent

        // ─────────────────────────────────────────────────────────────────
        // MORPHING SOLID ACTIVE-COLOR PLAYER PANEL
        // - Vertical poster card (320×~468) at left-center when lyrics show
        // - Horizontal sleek card (560×112) at top-center when lyrics hide/absent
        // ─────────────────────────────────────────────────────────────────
        Item {
            id: playerCardWrapper

            readonly property real screenW: root.parent ? root.parent.width : 1920
            readonly property real vertW: 344
            readonly property real vertH: Math.round(verticalContent.implicitHeight) + 32
            readonly property real horizW: 654
            readonly property real horizH: 134
            readonly property real idleW: 428
            readonly property real idleH: 180
            readonly property real topCenterMargin: root.forceNoLyrics
                ? root.lerp(128, 52, root.idleMorph)
                : root.lerp(68, 52, root.idleMorph)

            readonly property real targetTopW: root.lerp(horizW, idleW, root.idleMorph)
            readonly property real targetTopH: root.lerp(horizH, idleH, root.idleMorph)

            width: root.lerp(vertW, targetTopW, root.morph)
            height: root.lerp(vertH, targetTopH, root.morph)

            // Resting screen coordinates (nudged slightly toward center, aligned with active lyric)
            readonly property real restX: 30
            readonly property real restY: (parent.height - vertH) / 2
            // Target screen coordinates inside root's local frame (top-center)
            readonly property real topX: (screenW - targetTopW) / 2 - root.x
            readonly property real topY: topCenterMargin - root.y

            x: root.lerp(restX, topX, root.morph)
            y: root.lerp(restY, topY, root.morph)
            opacity: 1.0 - root.hideProgress
            visible: opacity > 0.005
            scale: root.lerp(1.0, 0.94, root.hideProgress)
            transform: Translate {
                x: root.lerp(-36, 0, root.morph) * root.hideProgress
                y: root.lerp(0, -32, root.morph) * root.hideProgress
            }

            readonly property real idleCardScale: root.lerp(1.0, 0.90, root.idleMorph)

            Rectangle {
                id: cardSurface
                anchors.fill: parent
                radius: root.lerp(28, 36, root.idleMorph)
                color: root.accent
                border.width: 0
                opacity: Math.max(0, Math.min(1.0, (0.72 - root.idleMorph) * 1.55))
                scale: playerCardWrapper.idleCardScale
                visible: opacity > 0.005
            }

            // ── VERTICAL POSTER LAYOUT (lyrics visible) ──────────────────
            ColumnLayout {
                id: verticalContent
                anchors {
                    top: parent.top
                    left: parent.left
                    right: parent.right
                    topMargin: 16
                    leftMargin: 16
                    rightMargin: 16
                }
                spacing: 17
                opacity: Math.max(0, 1.0 - root.morph * 3.0) * Math.max(0, 1.0 - root.idleMorph * 2.2)
                scale: playerCardWrapper.idleCardScale
                visible: opacity > 0.005

                // Full-width square album art with concentric 16px bezel
                Item {
                    Layout.alignment: Qt.AlignHCenter
                    Layout.preferredWidth: 312
                    Layout.preferredHeight: 312

                    Rectangle {
                        id: vArtMask
                        anchors.fill: parent
                        anchors.margins: 2
                        radius: 10
                        visible: false
                    }

                    Item {
                        anchors.fill: parent
                        anchors.margins: 2
                        layer.enabled: true
                        layer.effect: OpacityMask { maskSource: vArtMask }

                        Rectangle {
                            anchors.fill: parent
                            color: CF.ColorUtils.transparentize(root.onAccent, 0.86)
                            IdleMascot {
                                anchors.fill: parent
                                inkColor: root.onAccent
                                accentColor: root.accent
                                active: !root.hasPlayer || vArtImg.status !== Image.Ready
                                visible: !root.hasPlayer || vArtImg.status !== Image.Ready
                            }
                        }

                        Image {
                            id: vArtImg
                            anchors.fill: parent
                            source: root.artUrl
                            sourceSize: Qt.size(624, 624)
                            cache: false
                            fillMode: Image.PreserveAspectCrop
                            smooth: true
                            asynchronous: true
                            Accessible.role: Accessible.Graphic
                            Accessible.name: root.trackTitle.length > 0 ? `${root.trackTitle} album art` : "Album art"
                            opacity: status === Image.Ready ? 1 : 0
                            Behavior on opacity {
                                NumberAnimation { duration: 280; easing.type: Easing.BezierSpline; easing.bezierCurve: root.easeOut }
                            }
                        }
                    }

                    Rectangle {
                        anchors.fill: parent
                        radius: 12
                        color: "transparent"
                        border.width: 2
                        border.color: CF.ColorUtils.transparentize(root.onAccent, 0.35)
                    }
                }

                // Centered title & artist
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    spacing: 4

                    MarqueeText {
                        Layout.fillWidth: true
                        text: root.trackTitle.length > 0 ? root.trackTitle : "Not Playing"
                        horizontalAlignment: Text.AlignHCenter
                        pixelSize: 26
                        weight: Font.Bold
                        color: root.onAccent
                    }

                    MarqueeText {
                        Layout.fillWidth: true
                        visible: text.length > 0
                        text: root.trackArtist
                        horizontalAlignment: Text.AlignHCenter
                        pixelSize: 17
                        weight: Font.Medium
                        color: root.onAccent
                        opacity: 0.74
                    }
                }

                // Playback controls row
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 7

                    Item { Layout.fillWidth: true }

                    Rectangle {
                        Layout.preferredWidth: 44
                        Layout.preferredHeight: 44
                        radius: 22
                        activeFocusOnTab: root.canSeek && verticalContent.visible
                        color: vBack10Area.pressed
                            ? CF.ColorUtils.transparentize(root.onAccent, 0.78)
                            : (vBack10Area.containsMouse ? CF.ColorUtils.transparentize(root.onAccent, 0.88) : "transparent")
                        border.width: activeFocus ? 2 : 0
                        border.color: root.onAccent
                        opacity: root.canSeek ? (vBack10Area.containsMouse ? 1.0 : 0.82) : 0.24
                        Accessible.role: Accessible.Button
                        Accessible.name: "Seek back 10 seconds"
                        Keys.onReturnPressed: if (root.canSeek) root.seekBySeconds(-10)
                        Keys.onSpacePressed: if (root.canSeek) root.seekBySeconds(-10)
                        Behavior on color { ColorAnimation { duration: 110 } }
                        Behavior on opacity { NumberAnimation { duration: 280; easing.type: Easing.OutCubic } }
                        MaterialSymbol { anchors.centerIn: parent; text: "replay_10"; iconSize: 27; color: root.onAccent; Accessible.ignored: true }
                        MouseArea { id: vBack10Area; anchors.fill: parent; enabled: root.canSeek; hoverEnabled: root.canSeek; cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor; onClicked: root.seekBySeconds(-10) }
                    }

                    Rectangle {
                        Layout.preferredWidth: 50
                        Layout.preferredHeight: 50
                        radius: 25
                        activeFocusOnTab: MprisController.canGoPrevious && verticalContent.visible
                        color: vPrevArea.pressed
                            ? CF.ColorUtils.transparentize(root.onAccent, 0.78)
                            : (vPrevArea.containsMouse ? CF.ColorUtils.transparentize(root.onAccent, 0.88) : "transparent")
                        border.width: activeFocus ? 2 : 0
                        border.color: root.onAccent
                        opacity: MprisController.canGoPrevious ? (vPrevArea.containsMouse ? 1.0 : 0.90) : 0.30
                        Accessible.role: Accessible.Button
                        Accessible.name: "Previous track"
                        Keys.onReturnPressed: if (MprisController.canGoPrevious) MprisController.previous()
                        Keys.onSpacePressed: if (MprisController.canGoPrevious) MprisController.previous()
                        Behavior on color { ColorAnimation { duration: 110 } }
                        Behavior on opacity { NumberAnimation { duration: 110 } }
                        MaterialSymbol { anchors.centerIn: parent; text: "skip_previous"; iconSize: 32; fill: 1; color: root.onAccent; Accessible.ignored: true }
                        MouseArea { id: vPrevArea; anchors.fill: parent; enabled: MprisController.canGoPrevious; hoverEnabled: MprisController.canGoPrevious; cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor; onClicked: MprisController.previous() }
                    }

                    Rectangle {
                        Layout.preferredWidth: 66
                        Layout.preferredHeight: 66
                        radius: 33
                        activeFocusOnTab: MprisController.canTogglePlaying && verticalContent.visible
                        color: root.onAccent
                        border.width: activeFocus ? 2 : 0
                        border.color: root.inkPrimary
                        scale: vPlayArea.pressed ? 0.92 : (vPlayArea.containsMouse ? 1.07 : 1.0)
                        opacity: MprisController.canTogglePlaying ? 1.0 : 0.40
                        Accessible.role: Accessible.Button
                        Accessible.name: root.isPlaying ? "Pause" : "Play"
                        Keys.onReturnPressed: if (MprisController.canTogglePlaying) MprisController.togglePlaying()
                        Keys.onSpacePressed: if (MprisController.canTogglePlaying) MprisController.togglePlaying()
                        Behavior on scale { NumberAnimation { duration: 220; easing.type: Easing.BezierSpline; easing.bezierCurve: root.easeSwift } }
                        Behavior on opacity { NumberAnimation { duration: 110 } }
                        MaterialSymbol { anchors.centerIn: parent; text: root.isPlaying ? "pause" : "play_arrow"; iconSize: 37; fill: 1; color: root.accent; Accessible.ignored: true }
                        MouseArea { id: vPlayArea; anchors.fill: parent; enabled: MprisController.canTogglePlaying; hoverEnabled: MprisController.canTogglePlaying; cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor; onClicked: MprisController.togglePlaying() }
                    }

                    Rectangle {
                        Layout.preferredWidth: 50
                        Layout.preferredHeight: 50
                        radius: 25
                        activeFocusOnTab: MprisController.canGoNext && verticalContent.visible
                        color: vNextArea.pressed
                            ? CF.ColorUtils.transparentize(root.onAccent, 0.78)
                            : (vNextArea.containsMouse ? CF.ColorUtils.transparentize(root.onAccent, 0.88) : "transparent")
                        border.width: activeFocus ? 2 : 0
                        border.color: root.onAccent
                        opacity: MprisController.canGoNext ? (vNextArea.containsMouse ? 1.0 : 0.90) : 0.30
                        Accessible.role: Accessible.Button
                        Accessible.name: "Next track"
                        Keys.onReturnPressed: if (MprisController.canGoNext) MprisController.next()
                        Keys.onSpacePressed: if (MprisController.canGoNext) MprisController.next()
                        Behavior on color { ColorAnimation { duration: 110 } }
                        Behavior on opacity { NumberAnimation { duration: 110 } }
                        MaterialSymbol { anchors.centerIn: parent; text: "skip_next"; iconSize: 32; fill: 1; color: root.onAccent; Accessible.ignored: true }
                        MouseArea { id: vNextArea; anchors.fill: parent; enabled: MprisController.canGoNext; hoverEnabled: MprisController.canGoNext; cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor; onClicked: MprisController.next() }
                    }

                    Rectangle {
                        Layout.preferredWidth: 44
                        Layout.preferredHeight: 44
                        radius: 22
                        activeFocusOnTab: root.canSeek && verticalContent.visible
                        color: vFwd10Area.pressed
                            ? CF.ColorUtils.transparentize(root.onAccent, 0.78)
                            : (vFwd10Area.containsMouse ? CF.ColorUtils.transparentize(root.onAccent, 0.88) : "transparent")
                        border.width: activeFocus ? 2 : 0
                        border.color: root.onAccent
                        opacity: root.canSeek ? (vFwd10Area.containsMouse ? 1.0 : 0.82) : 0.24
                        Accessible.role: Accessible.Button
                        Accessible.name: "Seek forward 10 seconds"
                        Keys.onReturnPressed: if (root.canSeek) root.seekBySeconds(10)
                        Keys.onSpacePressed: if (root.canSeek) root.seekBySeconds(10)
                        Behavior on color { ColorAnimation { duration: 110 } }
                        Behavior on opacity { NumberAnimation { duration: 280; easing.type: Easing.OutCubic } }
                        MaterialSymbol { anchors.centerIn: parent; text: "forward_10"; iconSize: 27; color: root.onAccent; Accessible.ignored: true }
                        MouseArea { id: vFwd10Area; anchors.fill: parent; enabled: root.canSeek; hoverEnabled: root.canSeek; cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor; onClicked: root.seekBySeconds(10) }
                    }

                    Item { Layout.fillWidth: true }
                }

                // Bottom hide/show lyrics toggle
                Rectangle {
                    Layout.alignment: Qt.AlignHCenter
                    Layout.topMargin: -6
                    Layout.preferredWidth: 36
                    Layout.preferredHeight: 36
                    radius: 18
                    activeFocusOnTab: LyricsService.hasLyrics && verticalContent.visible
                    color: vLyricsArea.pressed
                        ? CF.ColorUtils.transparentize(root.onAccent, 0.78)
                        : (vLyricsArea.containsMouse ? CF.ColorUtils.transparentize(root.onAccent, 0.88) : "transparent")
                    border.width: activeFocus ? 2 : 0
                    border.color: root.onAccent
                    opacity: LyricsService.hasLyrics ? (vLyricsArea.containsMouse ? 1.0 : (root.lyricsHidden ? 0.55 : 0.84)) : 0.24
                    Accessible.role: Accessible.Button
                    Accessible.name: root.lyricsHidden ? "Show lyrics" : "Hide lyrics"
                    Keys.onReturnPressed: if (LyricsService.hasLyrics) LyricsService.lyricsHidden = !LyricsService.lyricsHidden
                    Keys.onSpacePressed: if (LyricsService.hasLyrics) LyricsService.lyricsHidden = !LyricsService.lyricsHidden
                    Behavior on color { ColorAnimation { duration: 110 } }
                    Behavior on opacity { NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }
                    MaterialSymbol { anchors.centerIn: parent; text: root.lyricsHidden ? "subtitles_off" : "lyrics"; iconSize: 21; fill: root.lyricsHidden ? 0 : 1; color: root.onAccent; Accessible.ignored: true }
                    MouseArea { id: vLyricsArea; anchors.fill: parent; enabled: LyricsService.hasLyrics; hoverEnabled: LyricsService.hasLyrics; cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor; onClicked: LyricsService.lyricsHidden = !LyricsService.lyricsHidden }
                }
            }

            // ── HORIZONTAL TOP-CENTER LAYOUT (lyrics hidden / unavailable) ──
            RowLayout {
                id: horizontalContent
                anchors {
                    fill: parent
                    margins: 12
                }
                spacing: 17
                opacity: Math.max(0, (root.morph - 0.55) / 0.45) * Math.max(0, 1.0 - root.idleMorph * 2.2)
                scale: playerCardWrapper.idleCardScale
                visible: opacity > 0.005

                // Concentric 110×110 square album art (radius 16 + padding 12 = card radius 28)
                Item {
                    Layout.preferredWidth: 110
                    Layout.preferredHeight: 110
                    Layout.alignment: Qt.AlignVCenter

                    Rectangle {
                        id: hArtMask
                        anchors.fill: parent
                        anchors.margins: 2
                        radius: 14
                        visible: false
                    }

                    Item {
                        anchors.fill: parent
                        anchors.margins: 2
                        layer.enabled: true
                        layer.effect: OpacityMask { maskSource: hArtMask }

                        Rectangle {
                            anchors.fill: parent
                            color: CF.ColorUtils.transparentize(root.onAccent, 0.86)
                            IdleMascot {
                                anchors.fill: parent
                                inkColor: root.onAccent
                                accentColor: root.accent
                                active: !root.hasPlayer || hArtImg.status !== Image.Ready
                                visible: !root.hasPlayer || hArtImg.status !== Image.Ready
                            }
                        }

                        Image {
                            id: hArtImg
                            anchors.fill: parent
                            source: root.artUrl
                            sourceSize: Qt.size(272, 272)
                            cache: false
                            fillMode: Image.PreserveAspectCrop
                            smooth: true
                            asynchronous: true
                            opacity: status === Image.Ready ? 1 : 0
                            Behavior on opacity {
                                NumberAnimation { duration: 280; easing.type: Easing.BezierSpline; easing.bezierCurve: root.easeOut }
                            }
                        }
                    }

                    Rectangle {
                        anchors.fill: parent
                        radius: 16
                        color: "transparent"
                        border.width: 2
                        border.color: CF.ColorUtils.transparentize(root.onAccent, 0.35)
                    }
                }

                // Track title & artist
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    Layout.alignment: Qt.AlignVCenter
                    spacing: 2

                    MarqueeText {
                        Layout.fillWidth: true
                        text: root.trackTitle.length > 0 ? root.trackTitle : "Not Playing"
                        horizontalAlignment: Text.AlignLeft
                        pixelSize: 23
                        weight: Font.Bold
                        color: root.onAccent
                    }

                    MarqueeText {
                        Layout.fillWidth: true
                        visible: text.length > 0
                        text: root.trackArtist
                        horizontalAlignment: Text.AlignLeft
                        pixelSize: 15
                        weight: Font.Medium
                        color: root.onAccent
                        opacity: 0.74
                    }
                }

                // Inline controls + lyrics toggle
                RowLayout {
                    Layout.alignment: Qt.AlignVCenter
                    spacing: 4

                    Rectangle {
                        Layout.preferredWidth: 40
                        Layout.preferredHeight: 40
                        radius: 20
                        activeFocusOnTab: root.canSeek && horizontalContent.visible
                        color: hBack10Area.pressed
                            ? CF.ColorUtils.transparentize(root.onAccent, 0.78)
                            : (hBack10Area.containsMouse ? CF.ColorUtils.transparentize(root.onAccent, 0.88) : "transparent")
                        border.width: activeFocus ? 2 : 0
                        border.color: root.onAccent
                        opacity: root.canSeek ? (hBack10Area.containsMouse ? 1.0 : 0.82) : 0.24
                        Accessible.role: Accessible.Button
                        Accessible.name: "Seek back 10 seconds"
                        Keys.onReturnPressed: if (root.canSeek) root.seekBySeconds(-10)
                        Keys.onSpacePressed: if (root.canSeek) root.seekBySeconds(-10)
                        Behavior on color { ColorAnimation { duration: 110 } }
                        Behavior on opacity { NumberAnimation { duration: 280; easing.type: Easing.OutCubic } }
                        MaterialSymbol { anchors.centerIn: parent; text: "replay_10"; iconSize: 23; color: root.onAccent; Accessible.ignored: true }
                        MouseArea { id: hBack10Area; anchors.fill: parent; enabled: root.canSeek; hoverEnabled: root.canSeek; cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor; onClicked: root.seekBySeconds(-10) }
                    }

                    Rectangle {
                        Layout.preferredWidth: 44
                        Layout.preferredHeight: 44
                        radius: 22
                        activeFocusOnTab: MprisController.canGoPrevious && horizontalContent.visible
                        color: hPrevArea.pressed
                            ? CF.ColorUtils.transparentize(root.onAccent, 0.78)
                            : (hPrevArea.containsMouse ? CF.ColorUtils.transparentize(root.onAccent, 0.88) : "transparent")
                        border.width: activeFocus ? 2 : 0
                        border.color: root.onAccent
                        opacity: MprisController.canGoPrevious ? (hPrevArea.containsMouse ? 1.0 : 0.90) : 0.30
                        Accessible.role: Accessible.Button
                        Accessible.name: "Previous track"
                        Keys.onReturnPressed: if (MprisController.canGoPrevious) MprisController.previous()
                        Keys.onSpacePressed: if (MprisController.canGoPrevious) MprisController.previous()
                        Behavior on color { ColorAnimation { duration: 110 } }
                        Behavior on opacity { NumberAnimation { duration: 110 } }
                        MaterialSymbol { anchors.centerIn: parent; text: "skip_previous"; iconSize: 28; fill: 1; color: root.onAccent; Accessible.ignored: true }
                        MouseArea { id: hPrevArea; anchors.fill: parent; enabled: MprisController.canGoPrevious; hoverEnabled: MprisController.canGoPrevious; cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor; onClicked: MprisController.previous() }
                    }

                    Rectangle {
                        Layout.preferredWidth: 56
                        Layout.preferredHeight: 56
                        radius: 28
                        activeFocusOnTab: MprisController.canTogglePlaying && horizontalContent.visible
                        color: root.onAccent
                        border.width: activeFocus ? 2 : 0
                        border.color: root.inkPrimary
                        scale: hPlayArea.pressed ? 0.92 : (hPlayArea.containsMouse ? 1.07 : 1.0)
                        opacity: MprisController.canTogglePlaying ? 1.0 : 0.40
                        Accessible.role: Accessible.Button
                        Accessible.name: root.isPlaying ? "Pause" : "Play"
                        Keys.onReturnPressed: if (MprisController.canTogglePlaying) MprisController.togglePlaying()
                        Keys.onSpacePressed: if (MprisController.canTogglePlaying) MprisController.togglePlaying()
                        Behavior on scale { NumberAnimation { duration: 220; easing.type: Easing.BezierSpline; easing.bezierCurve: root.easeSwift } }
                        Behavior on opacity { NumberAnimation { duration: 110 } }
                        MaterialSymbol { anchors.centerIn: parent; text: root.isPlaying ? "pause" : "play_arrow"; iconSize: 32; fill: 1; color: root.accent; Accessible.ignored: true }
                        MouseArea { id: hPlayArea; anchors.fill: parent; enabled: MprisController.canTogglePlaying; hoverEnabled: MprisController.canTogglePlaying; cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor; onClicked: MprisController.togglePlaying() }
                    }

                    Rectangle {
                        Layout.preferredWidth: 44
                        Layout.preferredHeight: 44
                        radius: 22
                        activeFocusOnTab: MprisController.canGoNext && horizontalContent.visible
                        color: hNextArea.pressed
                            ? CF.ColorUtils.transparentize(root.onAccent, 0.78)
                            : (hNextArea.containsMouse ? CF.ColorUtils.transparentize(root.onAccent, 0.88) : "transparent")
                        border.width: activeFocus ? 2 : 0
                        border.color: root.onAccent
                        opacity: MprisController.canGoNext ? (hNextArea.containsMouse ? 1.0 : 0.90) : 0.30
                        Accessible.role: Accessible.Button
                        Accessible.name: "Next track"
                        Keys.onReturnPressed: if (MprisController.canGoNext) MprisController.next()
                        Keys.onSpacePressed: if (MprisController.canGoNext) MprisController.next()
                        Behavior on color { ColorAnimation { duration: 110 } }
                        Behavior on opacity { NumberAnimation { duration: 110 } }
                        MaterialSymbol { anchors.centerIn: parent; text: "skip_next"; iconSize: 28; fill: 1; color: root.onAccent; Accessible.ignored: true }
                        MouseArea { id: hNextArea; anchors.fill: parent; enabled: MprisController.canGoNext; hoverEnabled: MprisController.canGoNext; cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor; onClicked: MprisController.next() }
                    }

                    Rectangle {
                        Layout.preferredWidth: 40
                        Layout.preferredHeight: 40
                        radius: 20
                        activeFocusOnTab: root.canSeek && horizontalContent.visible
                        color: hFwd10Area.pressed
                            ? CF.ColorUtils.transparentize(root.onAccent, 0.78)
                            : (hFwd10Area.containsMouse ? CF.ColorUtils.transparentize(root.onAccent, 0.88) : "transparent")
                        border.width: activeFocus ? 2 : 0
                        border.color: root.onAccent
                        opacity: root.canSeek ? (hFwd10Area.containsMouse ? 1.0 : 0.82) : 0.24
                        Accessible.role: Accessible.Button
                        Accessible.name: "Seek forward 10 seconds"
                        Keys.onReturnPressed: if (root.canSeek) root.seekBySeconds(10)
                        Keys.onSpacePressed: if (root.canSeek) root.seekBySeconds(10)
                        Behavior on color { ColorAnimation { duration: 110 } }
                        Behavior on opacity { NumberAnimation { duration: 280; easing.type: Easing.OutCubic } }
                        MaterialSymbol { anchors.centerIn: parent; text: "forward_10"; iconSize: 23; color: root.onAccent; Accessible.ignored: true }
                        MouseArea { id: hFwd10Area; anchors.fill: parent; enabled: root.canSeek; hoverEnabled: root.canSeek; cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor; onClicked: root.seekBySeconds(10) }
                    }

                    Rectangle {
                        Layout.preferredWidth: 38
                        Layout.preferredHeight: 38
                        radius: 19
                        visible: !root.forceNoLyrics
                        activeFocusOnTab: !root.forceNoLyrics && LyricsService.hasLyrics && horizontalContent.visible
                        color: hLyricsArea.pressed
                            ? CF.ColorUtils.transparentize(root.onAccent, 0.78)
                            : (hLyricsArea.containsMouse ? CF.ColorUtils.transparentize(root.onAccent, 0.88) : "transparent")
                        border.width: activeFocus ? 2 : 0
                        border.color: root.onAccent
                        opacity: LyricsService.hasLyrics ? (hLyricsArea.containsMouse ? 1.0 : (root.lyricsHidden ? 0.55 : 0.84)) : 0.24
                        Accessible.role: Accessible.Button
                        Accessible.name: root.lyricsHidden ? "Show lyrics" : "Hide lyrics"
                        Keys.onReturnPressed: if (LyricsService.hasLyrics) LyricsService.lyricsHidden = !LyricsService.lyricsHidden
                        Keys.onSpacePressed: if (LyricsService.hasLyrics) LyricsService.lyricsHidden = !LyricsService.lyricsHidden
                        Behavior on color { ColorAnimation { duration: 110 } }
                        Behavior on opacity { NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }
                        MaterialSymbol { anchors.centerIn: parent; text: root.lyricsHidden ? "subtitles_off" : "lyrics"; iconSize: 22; fill: root.lyricsHidden ? 0 : 1; color: root.onAccent; Accessible.ignored: true }
                        MouseArea { id: hLyricsArea; anchors.fill: parent; enabled: LyricsService.hasLyrics; hoverEnabled: LyricsService.hasLyrics; cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor; onClicked: LyricsService.lyricsHidden = !LyricsService.lyricsHidden }
                    }
                }
            }

        }

        // ─────────────────────────────────────────────────────────────────
        // CAT STAGE (glides smoothly across moods)
        // - Idle (nothing playing): top-center 152×152 sleeping cat + "Nothing Playing" cloud
        // - Desktop lyric mode (playing/paused): 152×152 cat perched above vertical panel
        // - Lock screen (playing/paused): 118×118 cat perched above horizontal panel
        // - Desktop no-lyric mode: completely hidden
        // ─────────────────────────────────────────────────────────────────
        Item {
            id: catStage
            z: -1
            readonly property real screenW: root.parent ? root.parent.width : 1920
            width: 428
            height: 180

            // Top-center idle coordinates (thought cloud sits to the right of idleCat)
            readonly property real idleStageX: (screenW - width) / 2 - root.x
            readonly property real idleStageY: 52 - root.y

            // Lock-step coordinates driven by root.morph so the cat rides the player card
            // smoothly on both lock (0 → 1) and unlock (1 → 0) at vsync 144 Hz.
            readonly property real vertCatSize: 152
            readonly property real lockCatSize: 118
            readonly property real playingCatSize: root.lerp(vertCatSize, lockCatSize, root.morph)

            readonly property real vertStageX: playerCardWrapper.restX + (playerCardWrapper.vertW - vertCatSize) / 2 - idleCat.x
            readonly property real vertStageY: playerCardWrapper.restY - height + 28
            readonly property real lockStageX: (playerCardWrapper.topX + playerCardWrapper.horizW / 2) - (idleCat.x + lockCatSize / 2)
            readonly property real lockStageY: playerCardWrapper.topY - height + 22

            readonly property real panelStageX: root.lerp(vertStageX, lockStageX, root.morph)
            readonly property real panelStageY: root.lerp(vertStageY, lockStageY, root.morph)

            x: root.lerp(panelStageX, idleStageX, root.idleMorph)
            y: root.lerp(panelStageY, idleStageY, root.idleMorph)

            readonly property bool shouldShowCat: root.forceNoLyrics || root.isIdle || !root.panelAtTopCenter
            readonly property real cloudOpacity: Math.max(0, (root.idleMorph - 0.25) / 0.75)
            readonly property bool cloudAnimating: root.isIdle && catStage.visible

            // Separate mode-visibility fade from hideProgress so Super+Shift+H
            // never double-eases or lags behind playerCardWrapper.
            property real showOpacity: shouldShowCat ? 1.0 : 0.0
            Behavior on showOpacity {
                NumberAnimation {
                    duration: 460
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: root.easeOut
                }
            }

            opacity: showOpacity * (1.0 - root.hideProgress)
            visible: opacity > 0.005
            transform: Translate {
                x: root.lerp(-36, 0, root.idleMorph) * root.hideProgress
                y: root.lerp(0, -28, root.idleMorph) * root.hideProgress
            }

            // Native vector-sized cat: rides root.morph between 152×152 (vertical lyric card / idle)
            // and 118×118 (horizontal lock-screen card). Stays active while fading out on hide.
            IdleMascot {
                id: idleCat
                width: root.lerp(catStage.playingCatSize, catStage.vertCatSize, root.idleMorph)
                height: width
                x: 16
                anchors.bottom: parent.bottom
                transformOrigin: Item.Bottom
                scale: root.lerp(1.0, 0.94, root.hideProgress)
                inkColor: "#000000"
                accentColor: root.accent
                outlineColor: root.accent
                outlineWidth: 1.4
                mode: !root.hasPlayer ? "sleep" : (root.isPlaying ? "dance" : "paused")
                active: catStage.visible
            }

            // Trailing thought bubble 1 (idle only)
            Rectangle {
                id: thoughtDot1
                width: 14
                height: 14
                radius: 7
                x: 152
                y: 88
                color: root.accent
                border.width: 2
                border.color: CF.ColorUtils.transparentize(root.onAccent, 0.35)
                opacity: catStage.cloudOpacity
                visible: opacity > 0.005
                scale: 0.72 + 0.28 * catStage.cloudOpacity

                SequentialAnimation on y {
                    running: catStage.cloudAnimating
                    loops: Animation.Infinite
                    NumberAnimation { from: 88; to: 83; duration: 1800; easing.type: Easing.InOutSine }
                    NumberAnimation { from: 83; to: 88; duration: 1800; easing.type: Easing.InOutSine }
                }
            }

            // Trailing thought bubble 2 (idle only)
            Rectangle {
                id: thoughtDot2
                width: 22
                height: 22
                radius: 11
                x: 172
                y: 65
                color: root.accent
                border.width: 2
                border.color: CF.ColorUtils.transparentize(root.onAccent, 0.35)
                opacity: catStage.cloudOpacity
                visible: opacity > 0.005
                scale: 0.72 + 0.28 * catStage.cloudOpacity

                SequentialAnimation on y {
                    running: catStage.cloudAnimating
                    loops: Animation.Infinite
                    NumberAnimation { from: 65; to: 59; duration: 2050; easing.type: Easing.InOutSine }
                    NumberAnimation { from: 59; to: 65; duration: 2050; easing.type: Easing.InOutSine }
                }
            }

            // Fluffy thought cloud saying "Nothing Playing" (idle only)
            Item {
                id: thoughtCloud
                width: 226
                height: 106
                x: 194
                y: 8
                opacity: catStage.cloudOpacity
                visible: opacity > 0.005
                transformOrigin: Item.BottomLeft
                scale: 0.86 + 0.14 * catStage.cloudOpacity

                SequentialAnimation on y {
                    running: catStage.cloudAnimating
                    loops: Animation.Infinite
                    NumberAnimation { from: 8; to: 3; duration: 2300; easing.type: Easing.InOutSine }
                    NumberAnimation { from: 3; to: 8; duration: 2300; easing.type: Easing.InOutSine }
                }

                Canvas {
                    id: cloudCanvas
                    anchors.fill: parent
                    renderStrategy: Canvas.Cooperative

                    Connections {
                        target: root
                        function onAccentChanged() {
                            cloudCanvas.requestPaint();
                        }
                        function onOnAccentChanged() {
                            cloudCanvas.requestPaint();
                        }
                    }

                    onPaint: {
                        const ctx = getContext("2d");
                        ctx.clearRect(0, 0, width, height);

                        // Generous padding (>= 6px on all sides) so no puff ever clips
                        const puffs = [
                            [46, 58, 28],
                            [76, 37, 26],
                            [113, 32, 26],
                            [152, 38, 26],
                            [180, 58, 26],
                            [150, 70, 24],
                            [108, 71, 25],
                            [68, 69, 23]
                        ];

                        // Pass 1: stroke each circle at 2× desired width so the fill
                        // in Pass 2 leaves a clean, seamless 2px outer border only.
                        ctx.strokeStyle = CF.ColorUtils.transparentize(root.onAccent, 0.35);
                        ctx.lineWidth = 4;
                        for (let i = 0; i < puffs.length; ++i) {
                            const [cx, cy, r] = puffs[i];
                            ctx.beginPath();
                            ctx.arc(cx, cy, r, 0, Math.PI * 2, false);
                            ctx.stroke();
                        }

                        // Pass 2: fill each puff individually (avoids even-odd overlap
                        // holes inside a single combined path) + solid center bridge.
                        ctx.fillStyle = root.accent;
                        ctx.fillRect(46, 38, 134, 34);
                        for (let i = 0; i < puffs.length; ++i) {
                            const [cx, cy, r] = puffs[i];
                            ctx.beginPath();
                            ctx.arc(cx, cy, r, 0, Math.PI * 2, false);
                            ctx.fill();
                        }
                    }
                }

                Text {
                    anchors.centerIn: parent
                    anchors.verticalCenterOffset: 2
                    text: "Nothing Playing"
                    font {
                        family: Appearance.font.family.expressive
                        pixelSize: 17
                        weight: Font.DemiBold
                        letterSpacing: 0.1
                    }
                    color: root.onAccent
                }
            }
        }

        // ─────────────────────────────────────────────────────────────────
        // RIGHT: Pure wallpaper-blended scrolling lyrics
        // Active line centered at exact same vertical midline as player card
        // ─────────────────────────────────────────────────────────────────
        Item {
            id: lyricsStage
            anchors {
                right: parent.right
                top: parent.top
                bottom: parent.bottom
            }
            width: Math.min(820, Math.max(440, parent.width - 490))
            opacity: 1.0 - root.hideProgress
            visible: opacity > 0.005
            transform: Translate {
                x: 32 * root.hideProgress
            }

            LinearGradient {
                id: verticalFadeMask
                anchors.fill: parent
                visible: false
                start: Qt.point(0, 0)
                end: Qt.point(0, height)
                gradient: Gradient {
                    GradientStop { position: 0.0; color: Qt.rgba(0, 0, 0, 0.0) }
                    GradientStop { position: 0.17; color: Qt.rgba(0, 0, 0, 1.0) }
                    GradientStop { position: 0.83; color: Qt.rgba(0, 0, 0, 1.0) }
                    GradientStop { position: 1.0; color: Qt.rgba(0, 0, 0, 0.0) }
                }
            }

            Item {
                id: maskedLyricsContainer
                anchors.fill: parent
                opacity: (!root.forceNoLyrics && LyricsService.hasLyrics && !root.lyricsHidden) ? (root.isPlaying ? 1.0 : 0.66) : 0.0
                visible: opacity > 0.005
                Behavior on opacity {
                    NumberAnimation {
                        duration: 320
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: root.easeOut
                    }
                }

                layer.enabled: true
                layer.effect: OpacityMask {
                    maskSource: verticalFadeMask
                }

                ListView {
                    id: lyricsList
                    anchors.fill: parent
                    interactive: false
                    clip: true
                    spacing: 22
                    model: LyricsService.lines
                    currentIndex: Math.max(0, LyricsService.currentIndex)

                    preferredHighlightBegin: height * 0.44
                    preferredHighlightEnd: height * 0.56
                    highlightRangeMode: ListView.StrictlyEnforceRange
                    highlightMoveDuration: 420
                    highlightMoveVelocity: -1

                    header: Item { width: 1; height: lyricsList.height * 0.44 }
                    footer: Item { width: 1; height: lyricsList.height * 0.44 }

                    delegate: Item {
                        id: lineDelegate
                        required property int index
                        required property var modelData

                        readonly property bool isActive: index === LyricsService.currentIndex
                        readonly property bool isUpcomingOpeningLine: LyricsService.isSynced
                            && index === 0 && LyricsService.openingLinePending
                        readonly property int dist: LyricsService.isSynced
                            ? Math.abs(index - Math.max(0, LyricsService.currentIndex))
                            : Math.min(index, 4)

                        width: lyricsList.width
                        height: lyricText.implicitHeight

                        readonly property real targetOpacity: {
                            if (isUpcomingOpeningLine) return 0.66;
                            if (isActive) return 1.0;
                            if (!LyricsService.isSynced) return 0.66;
                            if (dist === 1) return 0.44;
                            if (dist === 2) return 0.22;
                            return 0.09;
                        }

                        Text {
                            id: lyricText
                            width: parent.width
                            text: lineDelegate.modelData.text ?? ""
                            wrapMode: Text.WordWrap
                            horizontalAlignment: Text.AlignRight
                            lineHeight: 1.16
                            font {
                                family: Appearance.font.family.expressive
                                pixelSize: root.lyricFontSize
                                weight: lineDelegate.isActive && !lineDelegate.isUpcomingOpeningLine ? Font.ExtraBold : Font.Medium
                            }
                            color: lineDelegate.isActive && !lineDelegate.isUpcomingOpeningLine ? root.accentBright : root.inkPrimary
                            opacity: lineDelegate.targetOpacity
                            transformOrigin: Item.Right
                            scale: lineDelegate.isActive && !lineDelegate.isUpcomingOpeningLine ? 1.0 : 0.80

                            Behavior on opacity {
                                NumberAnimation {
                                    duration: 340
                                    easing.type: Easing.BezierSpline
                                    easing.bezierCurve: root.easeOut
                                }
                            }
                            Behavior on color {
                                ColorAnimation {
                                    duration: 280
                                    easing.type: Easing.OutCubic
                                }
                            }
                            Behavior on scale {
                                NumberAnimation {
                                    duration: 340
                                    easing.type: Easing.BezierSpline
                                    easing.bezierCurve: root.easeOut
                                }
                            }

                        }
                    }
                }
            }
        }
    }
}
