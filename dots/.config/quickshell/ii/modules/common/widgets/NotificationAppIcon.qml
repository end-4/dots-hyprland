import qs.modules.common
import qs.modules.common.functions
import Qt5Compat.GraphicalEffects
import QtQuick
import Quickshell
import Quickshell.Widgets
import Quickshell.Services.Notifications

MaterialShape { // App icon
    id: root
    property var appIcon: ""
    property var desktopEntry: ""
    property var appName: ""
    property var summary: ""
    // A notification's picture can be gone: the app deleted its temp file (Chrome), or the shell restarted and the
    // in-memory image (image://qsimage/...) went with it. Fall back to the app icon, then to a Material symbol.
    property string brokenImage: ""
    property string brokenIconFile: ""
    readonly property string imageSource: {
        const img = (root.image ?? "").toString();
        const named = img.match(/^image:\/\/icon\/([^?]*)/);
        if (!named) return img;
        // Load paths as files: the icon provider reports success for a missing file and draws a checkerboard
        if (named[1].startsWith("/")) return "file://" + named[1];
        return Quickshell.hasThemeIcon(named[1]) ? img : "";
    }
    readonly property bool hasImage: imageSource !== "" && imageSource !== brokenImage

    readonly property bool appIconIsFile: /^(file:\/\/|\/)/.test((root.appIcon ?? "").toString())
    readonly property string iconFile: !appIconIsFile ? "" : appIcon.toString().startsWith("/") ? "file://" + appIcon : appIcon.toString()
    readonly property string iconSource: {
        if (iconFile !== "" && iconFile !== brokenIconFile) return iconFile;
        const entry = (root.desktopEntry ?? "").toString();
        // Desktop entries browsers generate for web apps: chrome-xxxx-Default, msedge-xxxx-Default...
        const browser = entry.match(/^(chrome|chromium|msedge|brave|vivaldi)-/)?.[1] ?? "";
        const names = [
            appIconIsFile ? "" : (root.appIcon ?? "").toString(),
            ({ "chrome": "google-chrome", "msedge": "microsoft-edge" })[browser] ?? browser,
            entry,     // Telegram leaves app_icon empty and only sets desktop-entry
            (root.appName ?? "").toString().toLowerCase().replace(/[^a-z0-9]+/g, "-").replace(/^-+|-+$/g, "")   // Google Chrome → google-chrome
        ];
        const found = names.find(n => n !== "" && Quickshell.hasThemeIcon(n));
        return found ? Quickshell.iconPath(found) : "";
    }
    readonly property bool hasIcon: iconSource !== ""
    property var urgency: NotificationUrgency.Normal
    property bool isUrgent: urgency === NotificationUrgency.Critical
    property var image: ""
    property real materialIconScale: 0.57
    property real appIconScale: 0.8
    property real smallAppIconScale: 0.49
    property real materialIconSize: implicitSize * materialIconScale
    property real appIconSize: implicitSize * appIconScale
    property real smallAppIconSize: implicitSize * smallAppIconScale

    implicitSize: 38 * scale
    property list<var> urgentShapes: [
        MaterialShape.Shape.VerySunny,
        MaterialShape.Shape.SoftBurst,
    ]
    shape: isUrgent ? urgentShapes[Math.floor(Math.random() * urgentShapes.length)] : MaterialShape.Shape.Circle

    color: isUrgent ? Appearance.colors.colPrimaryContainer : Appearance.colors.colSecondaryContainer
    Loader {
        id: materialSymbolLoader
        active: !root.hasIcon && !root.hasImage
        anchors.fill: parent
        sourceComponent: MaterialSymbol {
            text: {
                const defaultIcon = NotificationUtils.findSuitableMaterialSymbol("")
                const guessedIcon = NotificationUtils.findSuitableMaterialSymbol(root.summary)
                return (root.urgency == NotificationUrgency.Critical && guessedIcon === defaultIcon) ?
                    "priority_high" : guessedIcon
            }
            anchors.fill: parent
            color: isUrgent ? Appearance.colors.colOnPrimaryContainer : Appearance.colors.colOnSecondaryContainer
            iconSize: root.materialIconSize
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
        }
    }
    Loader {
        id: appIconLoader
        active: !root.hasImage && root.hasIcon
        anchors.centerIn: parent
        sourceComponent: IconImage {
            id: appIconImage
            implicitSize: root.appIconSize
            asynchronous: false   // KDE's icon loader isn't thread-safe, icons randomly go missing when async
            source: root.iconSource
            onStatusChanged: if (status === Image.Error && root.iconFile !== "") root.brokenIconFile = root.iconFile
        }
    }
    Loader {
        id: notifImageLoader
        active: root.hasImage
        anchors.fill: parent
        sourceComponent: Item {
            anchors.fill: parent
            StyledImage {
                id: notifImage
                anchors.fill: parent
                readonly property int size: parent.width

                source: root.imageSource
                onStatusChanged: if (status === Image.Error) root.brokenImage = root.imageSource
                fillMode: Image.PreserveAspectCrop
                cache: false
                antialiasing: true
                asynchronous: true

                layer.enabled: true
                layer.effect: OpacityMask {
                    maskSource: Rectangle {
                        width: notifImage.size
                        height: notifImage.size
                        radius: Appearance.rounding.full
                    }
                }
            }
            Loader {
                id: notifImageAppIconLoader
                active: root.hasIcon
                anchors.bottom: parent.bottom
                anchors.right: parent.right
                sourceComponent: IconImage {
                    implicitSize: root.smallAppIconSize
                    asynchronous: false   // KDE's icon loader isn't thread-safe, icons randomly go missing when async
                    source: root.iconSource
                    onStatusChanged: if (status === Image.Error && root.iconFile !== "") root.brokenIconFile = root.iconFile
                }
            }
        }
    }
}