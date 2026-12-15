import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Widgets
import qs.services
import qs.modules.common
import qs.modules.common.widgets

ContentPage {
    forceWidth: true

    Component.onCompleted: {
        if (!DotsUpdate.info && !DotsUpdate.checking)
            DotsUpdate.check();
    }

    ContentSection {
        icon: "box"
        title: Translation.tr("Distro")
        
        RowLayout {
            Layout.alignment: Qt.AlignHCenter
            spacing: 20
            Layout.topMargin: 10
            Layout.bottomMargin: 10
            IconImage {
                implicitSize: 80
                source: Quickshell.iconPath(SystemInfo.logo)
            }
            ColumnLayout {
                Layout.alignment: Qt.AlignVCenter
                // spacing: 10
                StyledText {
                    text: SystemInfo.distroName
                    font.pixelSize: Appearance.font.pixelSize.title
                }
                StyledText {
                    font.pixelSize: Appearance.font.pixelSize.normal
                    text: SystemInfo.homeUrl
                    textFormat: Text.MarkdownText
                    onLinkActivated: (link) => {
                        Qt.openUrlExternally(link)
                    }
                    PointingHandLinkHover {}
                }
            }
        }

        Flow {
            Layout.fillWidth: true
            spacing: 5

            RippleButtonWithIcon {
                materialIcon: "auto_stories"
                mainText: Translation.tr("Documentation")
                onClicked: {
                    Qt.openUrlExternally(SystemInfo.documentationUrl)
                }
            }
            RippleButtonWithIcon {
                materialIcon: "support"
                mainText: Translation.tr("Help & Support")
                onClicked: {
                    Qt.openUrlExternally(SystemInfo.supportUrl)
                }
            }
            RippleButtonWithIcon {
                materialIcon: "bug_report"
                mainText: Translation.tr("Report a Bug")
                onClicked: {
                    Qt.openUrlExternally(SystemInfo.bugReportUrl)
                }
            }
            RippleButtonWithIcon {
                materialIcon: "policy"
                materialIconFill: false
                mainText: Translation.tr("Privacy Policy")
                onClicked: {
                    Qt.openUrlExternally(SystemInfo.privacyPolicyUrl)
                }
            }
            
        }

    }
    ContentSection {
        icon: "folder_managed"
        title: Translation.tr("Dotfiles")

        RowLayout {
            Layout.alignment: Qt.AlignHCenter
            spacing: 20
            Layout.topMargin: 10
            Layout.bottomMargin: 10
            IconImage {
                implicitSize: 80
                source: Quickshell.iconPath("illogical-impulse")
            }
            ColumnLayout {
                Layout.alignment: Qt.AlignVCenter
                // spacing: 10
                StyledText {
                    text: Translation.tr("illogical-impulse")
                    font.pixelSize: Appearance.font.pixelSize.title
                }
                StyledText {
                    text: "https://github.com/end-4/dots-hyprland"
                    font.pixelSize: Appearance.font.pixelSize.normal
                    textFormat: Text.MarkdownText
                    onLinkActivated: (link) => {
                        Qt.openUrlExternally(link)
                    }
                    PointingHandLinkHover {}
                }
            }
        }

        // Update status: compares the installed checkout against upstream main
        ColumnLayout {
            Layout.fillWidth: true
            Layout.topMargin: 6
            spacing: 6

            StyledText {
                Layout.fillWidth: true
                font.pixelSize: Appearance.font.pixelSize.small
                color: Appearance.colors.colSubtext
                elide: Text.ElideRight
                text: {
                    if (!DotsUpdate.info || !DotsUpdate.info.ok)
                        return Translation.tr("Installed version unavailable");
                    const info = DotsUpdate.info;
                    return Translation.tr("Installed %1 · %2 · branch %3")
                        .arg(info.local.sha).arg(info.local.date).arg(info.branch);
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                MaterialSymbol {
                    text: {
                        if (DotsUpdate.error.length > 0 || (DotsUpdate.info && !DotsUpdate.info.ok))
                            return "error";
                        if (!DotsUpdate.info)
                            return "hourglass_empty";
                        if (DotsUpdate.hasUpdates)
                            return "new_releases";
                        if (DotsUpdate.offline)
                            return "cloud_off";
                        return "check_circle";
                    }
                    iconSize: Appearance.font.pixelSize.huge
                    color: {
                        if (DotsUpdate.error.length > 0 || (DotsUpdate.info && !DotsUpdate.info.ok))
                            return Appearance.colors.colError;
                        if (DotsUpdate.hasUpdates)
                            return Appearance.colors.colTertiary;
                        return Appearance.colors.colPrimary;
                    }
                }
                StyledText {
                    Layout.fillWidth: true
                    wrapMode: Text.Wrap
                    font.pixelSize: Appearance.font.pixelSize.normal
                    text: {
                        if (DotsUpdate.error.length > 0)
                            return Translation.tr("Update check failed: %1").arg(DotsUpdate.error);
                        if (!DotsUpdate.info)
                            return DotsUpdate.checking ? Translation.tr("Checking for updates…") : Translation.tr("Not checked yet");
                        const info = DotsUpdate.info;
                        if (!info.ok)
                            return info.error || Translation.tr("Update check failed");
                        if (DotsUpdate.offline)
                            return Translation.tr("GitHub unreachable — showing the last known state");
                        if (info.updates)
                            return Translation.tr("%1 new commit(s) upstream").arg(info.behind);
                        if (info.ahead > 0)
                            return Translation.tr("Up to date (%1 local commit(s) ahead)").arg(info.ahead);
                        return Translation.tr("Up to date");
                    }
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                visible: DotsUpdate.hasUpdates
                spacing: 2

                Repeater {
                    model: DotsUpdate.hasUpdates ? DotsUpdate.info.commits : []
                    delegate: RowLayout {
                        required property var modelData
                        Layout.fillWidth: true
                        spacing: 8
                        StyledText {
                            text: modelData.sha
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            color: Appearance.colors.colPrimary
                        }
                        StyledText {
                            Layout.fillWidth: true
                            text: modelData.subject
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            elide: Text.ElideRight
                        }
                        StyledText {
                            text: modelData.rel
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            color: Appearance.colors.colSubtext
                        }
                    }
                }
            }

            NoticeBox {
                Layout.fillWidth: true
                visible: !!(DotsUpdate.info && DotsUpdate.info.ok && DotsUpdate.info.liveDrift > 0)
                materialIcon: "shield"
                text: Translation.tr("%1 file(s) of the live shell differ from the checkout. The updater backs them up and keeps your local copies.").arg(DotsUpdate.info ? DotsUpdate.info.liveDrift : 0)
            }

            Flow {
                Layout.fillWidth: true
                spacing: 5

                RippleButtonWithIcon {
                    materialIcon: "refresh"
                    enabled: !DotsUpdate.checking
                    mainText: DotsUpdate.checking ? Translation.tr("Checking…") : Translation.tr("Check for updates")
                    onClicked: DotsUpdate.check()
                }
                RippleButtonWithIcon {
                    materialIcon: "system_update_alt"
                    mainText: Translation.tr("Update…")
                    onClicked: DotsUpdate.update()
                }
                RippleButtonWithIcon {
                    materialIcon: "open_in_new"
                    mainText: Translation.tr("Commit history")
                    onClicked: Qt.openUrlExternally("https://github.com/end-4/dots-hyprland/commits/main")
                }
            }

            RippleButton {
                id: autoCheckButton
                Layout.fillWidth: true
                implicitHeight: 40
                colBackground: Appearance.colors.colLayer1
                colBackgroundHover: Appearance.colors.colLayer1Hover
                onClicked: Config.options.dotsUpdate.enableCheck = !Config.options.dotsUpdate.enableCheck

                contentItem: RowLayout {
                    spacing: 10
                    MaterialSymbol {
                        text: "notifications_active"
                        iconSize: Appearance.font.pixelSize.larger
                        color: Appearance.colors.colOnLayer1
                    }
                    StyledText {
                        Layout.fillWidth: true
                        text: Translation.tr("Check for updates in the background and notify me")
                        font.pixelSize: Appearance.font.pixelSize.small
                        color: Appearance.colors.colOnLayer1
                    }
                    StyledSwitch {
                        Layout.fillWidth: false
                        checked: Config.options.dotsUpdate.enableCheck
                        onClicked: autoCheckButton.clicked()
                    }
                }
            }
        }

        Flow {
            Layout.fillWidth: true
            spacing: 5

            RippleButtonWithIcon {
                materialIcon: "auto_stories"
                mainText: Translation.tr("Documentation")
                onClicked: {
                    Qt.openUrlExternally("https://end-4.github.io/dots-hyprland-wiki/en/ii-qs/02usage/")
                }
            }
            RippleButtonWithIcon {
                materialIcon: "adjust"
                materialIconFill: false
                mainText: Translation.tr("Issues")
                onClicked: {
                    Qt.openUrlExternally("https://github.com/end-4/dots-hyprland/issues")
                }
            }
            RippleButtonWithIcon {
                materialIcon: "forum"
                mainText: Translation.tr("Discussions")
                onClicked: {
                    Qt.openUrlExternally("https://github.com/end-4/dots-hyprland/discussions")
                }
            }
            RippleButtonWithIcon {
                materialIcon: "favorite"
                mainText: Translation.tr("Donate")
                onClicked: {
                    Qt.openUrlExternally("https://github.com/sponsors/end-4")
                }
            }

            
        }
    }
}
