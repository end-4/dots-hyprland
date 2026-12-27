pragma ComponentBehavior: Bound

import QtQuick
import qs
import qs.modules.common

Item {
    id: mq

    property string text: ""
    property color color: Appearance.colors.colOnPrimary
    property int pixelSize: 16
    property int weight: Font.Normal
    property int horizontalAlignment: Text.AlignLeft
    property real scrollSpeed: 40 // px/sec

    readonly property real overflow: Math.max(0, label.implicitWidth - width)
    readonly property bool needsScroll: overflow > 2 && visible && width > 0
    property real offsetX: 0

    clip: true
    implicitHeight: label.implicitHeight

    onTextChanged: offsetX = 0
    onNeedsScrollChanged: if (!needsScroll) offsetX = 0

    Text {
        id: label
        text: mq.text
        color: mq.color
        font {
            family: Appearance.font.family.expressive
            pixelSize: mq.pixelSize
            weight: mq.weight
        }
        width: mq.needsScroll ? implicitWidth : mq.width
        horizontalAlignment: mq.needsScroll ? Text.AlignLeft : mq.horizontalAlignment
        transform: Translate { x: mq.needsScroll ? -mq.offsetX : 0 }
    }

    SequentialAnimation on offsetX {
        running: mq.needsScroll
        loops: Animation.Infinite

        PauseAnimation { duration: 1500 }
        NumberAnimation {
            to: mq.overflow
            duration: Math.max(1200, Math.round((mq.overflow / mq.scrollSpeed) * 1000))
            easing.type: Easing.InOutSine
        }
        PauseAnimation { duration: 1600 }
        NumberAnimation {
            to: 0
            duration: Math.max(1000, Math.round((mq.overflow / (mq.scrollSpeed * 1.4)) * 1000))
            easing.type: Easing.InOutSine
        }
    }
}
