import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets

Item {
    id: root

    property int selectedIndex: 0
    property bool showShortcuts: false
    property bool confirmClearHistory: false
    property string episodeFilter: ""
    property real lastMouseX: -1
    property real lastMouseY: -1

    function updateHoverSelection(item, mouse, index) {
        const pt = item.mapToItem(root, mouse.x, mouse.y);
        if (Math.abs(pt.x - root.lastMouseX) > 1.5 || Math.abs(pt.y - root.lastMouseY) > 1.5) {
            root.lastMouseX = pt.x;
            root.lastMouseY = pt.y;
            root.selectedIndex = index;
        }
    }

    // Active accent + theme surface palette tokens
    readonly property color colAccent: Appearance.colors.colPrimary
    readonly property color colOnAccent: Appearance.colors.colOnPrimary
    readonly property color colAccentSoft: Qt.rgba(colAccent.r, colAccent.g, colAccent.b, 0.16)
    readonly property color colAccentHover: Qt.rgba(colAccent.r, colAccent.g, colAccent.b, 0.24)
    readonly property color colSurface: Appearance.colors.colLayer2
    readonly property color colSurfaceLifted: Appearance.colors.colLayer3

    readonly property var filteredEpisodes: {
        const list = AniCli.episodes || [];
        const q = root.episodeFilter.trim();
        if (q.length === 0)
            return list;
        return list.filter(item => String(item.ep).includes(q));
    }

    readonly property int currentItemCount: {
        if (AniCli.view === "home")
            return AniCli.history.length;
        if (AniCli.view === "search")
            return AniCli.searchResults.length;
        if (AniCli.view === "episodes")
            return root.filteredEpisodes.length;
        return 0;
    }

    function clampSelection() {
        const count = root.currentItemCount;
        if (count <= 0)
            root.selectedIndex = 0;
        else if (root.selectedIndex >= count)
            root.selectedIndex = count - 1;
        else if (root.selectedIndex < 0)
            root.selectedIndex = 0;
    }

    function focusSearch() {
        root.showShortcuts = false;
        searchField.forceActiveFocus();
        searchField.selectAll();
    }

    function focusBody() {
        root.forceActiveFocus();
    }

    function activateSelected() {
        if (AniCli.view === "home" && AniCli.history[root.selectedIndex]) {
            AniCli.openAnime(AniCli.history[root.selectedIndex]);
        } else if (AniCli.view === "search" && AniCli.searchResults[root.selectedIndex]) {
            AniCli.openAnime(AniCli.searchResults[root.selectedIndex]);
        } else if (AniCli.view === "episodes" && AniCli.selectedAnime && root.filteredEpisodes[root.selectedIndex]) {
            const ep = root.filteredEpisodes[root.selectedIndex].ep;
            AniCli.playEpisode(AniCli.selectedAnime.id, AniCli.selectedAnime.title, ep);
        }
    }

    function ensureVisible() {
        const view = AniCli.view === "home" ? historyList
            : (AniCli.view === "search" ? searchList : (AniCli.view === "episodes" ? episodeGrid : null));
        if (!view)
            return;
        const safeHeight = Math.max(80, view.height - 112);
        let item = view.itemAtIndex(root.selectedIndex);
        if (!item) {
            view.positionViewAtIndex(root.selectedIndex, ListView.Contain);
            item = view.itemAtIndex(root.selectedIndex);
            if (!item)
                return;
        }
        const itemBottom = item.y + item.height;
        if (itemBottom > view.contentY + safeHeight) {
            view.contentY = Math.max(0, itemBottom - safeHeight);
        } else if (item.y < view.contentY) {
            view.contentY = Math.max(0, item.y);
        }
    }

    function moveSelection(delta) {
        if (root.currentItemCount <= 0)
            return;
        const next = Math.max(0, Math.min(root.currentItemCount - 1, root.selectedIndex + delta));
        if (next !== root.selectedIndex) {
            root.selectedIndex = next;
            root.ensureVisible();
        }
    }

    function moveGridSelection(deltaCols) {
        if (root.currentItemCount <= 0)
            return;
        const next = root.selectedIndex + deltaCols;
        if (next >= 0 && next < root.currentItemCount) {
            root.selectedIndex = next;
            root.ensureVisible();
        }
    }

    function selectLastWatchedEpisode() {
        if (!AniCli.selectedAnime)
            return;
        const last = String(AniCli.selectedAnime.lastEp || "");
        if (last.length > 0) {
            const list = root.filteredEpisodes;
            for (let i = 0; i < list.length; i++) {
                if (String(list[i].ep) === last) {
                    root.selectedIndex = i;
                    root.ensureVisible();
                    return;
                }
            }
        }
        root.selectedIndex = 0;
    }

    onFocusChanged: {
        if (root.focus && !searchField.activeFocus && !episodeFilterField.activeFocus)
            root.clampSelection();
    }

    Connections {
        target: AniCli
        function onViewChanged() {
            root.selectedIndex = 0;
            root.confirmClearHistory = false;
            if (AniCli.view !== "episodes")
                root.episodeFilter = "";
            if (AniCli.view === "home" && !searchField.activeFocus)
                searchField.text = "";
        }
        function onHistoryUpdated() { root.clampSelection(); }
        function onSearchCompleted() { root.selectedIndex = 0; }
        function onEpisodesLoaded() { root.selectLastWatchedEpisode(); }
    }

    Timer {
        id: confirmResetTimer
        interval: 3500
        onTriggered: root.confirmClearHistory = false
    }

    Keys.onPressed: (event) => {
        const textFieldFocused = searchField.activeFocus || episodeFilterField.activeFocus;

        if (event.key === Qt.Key_Escape) {
            if (root.showShortcuts) {
                root.showShortcuts = false;
            } else if (textFieldFocused) {
                if (episodeFilterField.activeFocus && root.episodeFilter.length > 0)
                    root.episodeFilter = "";
                else
                    root.focusBody();
            } else if (AniCli.view !== "home") {
                AniCli.goBack();
            } else {
                event.accepted = false;
                return;
            }
            event.accepted = true;
            return;
        }

        if ((event.modifiers & Qt.ControlModifier) && event.key === Qt.Key_F) {
            root.focusSearch();
            event.accepted = true;
            return;
        }

        if (textFieldFocused)
            return;

        if (event.text === "/") {
            root.focusSearch();
            event.accepted = true;
        } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
            root.activateSelected();
            event.accepted = true;
        } else if (event.key === Qt.Key_Backspace && AniCli.view !== "home") {
            AniCli.goBack();
            event.accepted = true;
        } else if (event.key === Qt.Key_Down) {
            if (AniCli.view === "episodes")
                root.moveGridSelection(episodeGrid.columns);
            else
                root.moveSelection(1);
            event.accepted = true;
        } else if (event.key === Qt.Key_Up) {
            if (AniCli.view === "episodes")
                root.moveGridSelection(-episodeGrid.columns);
            else
                root.moveSelection(-1);
            event.accepted = true;
        } else if (event.key === Qt.Key_Right && AniCli.view === "episodes") {
            root.moveSelection(1);
            event.accepted = true;
        } else if (event.key === Qt.Key_Left && AniCli.view === "episodes") {
            root.moveSelection(-1);
            event.accepted = true;
        }
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 8
        spacing: 12

        // ── Top Search & Controls Header ──────────────────────────────
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 10

            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 46
                radius: Appearance.rounding.normal
                color: searchField.activeFocus ? root.colAccentSoft : root.colSurfaceLifted
                border.width: 0
                Behavior on color { ColorAnimation { duration: 150 } }

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 14
                    anchors.rightMargin: 8
                    spacing: 8

                    MaterialSymbol {
                        text: "search"
                        iconSize: 20
                        color: searchField.activeFocus ? root.colAccent : Appearance.colors.colSubtext
                        Behavior on color { ColorAnimation { duration: 150 } }
                    }

                    TextInput {
                        id: searchField
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        verticalAlignment: TextInput.AlignVCenter
                        color: Appearance.colors.colOnLayer1
                        selectionColor: root.colAccent
                        selectedTextColor: root.colOnAccent
                        font.pixelSize: Appearance.font.pixelSize.normal
                        selectByMouse: true
                        clip: true

                        Keys.onDownPressed: (event) => {
                            if (root.currentItemCount > 0) {
                                event.accepted = true;
                                root.selectedIndex = 0;
                                Qt.callLater(() => {
                                    root.focusBody();
                                    root.ensureVisible();
                                });
                            }
                        }
                        Keys.onUpPressed: (event) => {
                            if (root.currentItemCount > 0) {
                                event.accepted = true;
                                root.selectedIndex = root.currentItemCount - 1;
                                Qt.callLater(() => {
                                    root.focusBody();
                                    root.ensureVisible();
                                });
                            }
                        }
                        Keys.onReturnPressed: (event) => {
                            event.accepted = true;
                            root.showShortcuts = false;
                            AniCli.search(text);
                            Qt.callLater(root.focusBody);
                        }
                        Keys.onEnterPressed: (event) => {
                            event.accepted = true;
                            root.showShortcuts = false;
                            AniCli.search(text);
                            Qt.callLater(root.focusBody);
                        }

                        StyledText {
                            anchors.fill: parent
                            verticalAlignment: Text.AlignVCenter
                            text: Translation.tr("Search anime...")
                            color: Appearance.colors.colSubtext
                            font.pixelSize: Appearance.font.pixelSize.normal
                            visible: searchField.text.length === 0 && !searchField.activeFocus
                        }
                    }

                    RippleButton {
                        visible: searchField.text.length > 0
                        implicitWidth: 30
                        implicitHeight: 30
                        padding: 0
                        buttonRadius: Appearance.rounding.full
                        colBackground: "transparent"
                        colBackgroundHover: root.colAccentHover
                        onClicked: {
                            searchField.text = "";
                            AniCli.search("");
                            root.focusSearch();
                        }
                        contentItem: MaterialSymbol {
                            horizontalAlignment: Text.AlignHCenter
                            verticalAlignment: Text.AlignVCenter
                            text: "close"
                            iconSize: 18
                            color: Appearance.colors.colOnLayer1
                        }
                    }

                    RippleButton {
                        implicitWidth: 32
                        implicitHeight: 32
                        padding: 0
                        buttonRadius: Appearance.rounding.small
                        colBackground: searchField.text.trim().length > 0 ? root.colAccent : "transparent"
                        colBackgroundHover: searchField.text.trim().length > 0 ? Qt.lighter(root.colAccent, 1.12) : root.colAccentHover
                        onClicked: {
                            root.showShortcuts = false;
                            AniCli.search(searchField.text);
                            root.focusBody();
                        }
                        contentItem: MaterialSymbol {
                            horizontalAlignment: Text.AlignHCenter
                            verticalAlignment: Text.AlignVCenter
                            text: "arrow_forward"
                            iconSize: 18
                            color: searchField.text.trim().length > 0 ? root.colOnAccent : Appearance.colors.colOnLayer1
                        }
                    }
                }
            }

            // Segmented control strip
            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                Rectangle {
                    implicitHeight: 32
                    implicitWidth: modeRow.implicitWidth + 6
                    radius: Appearance.rounding.full
                    color: root.colSurface
                    border.width: 0

                    RowLayout {
                        id: modeRow
                        anchors.centerIn: parent
                        spacing: 2

                        RippleButton {
                            implicitHeight: 26
                            implicitWidth: subTxt.implicitWidth + 18
                            padding: 0
                            buttonRadius: Appearance.rounding.full
                            colBackground: AniCli.mode === "sub" ? root.colAccent : "transparent"
                            colBackgroundHover: AniCli.mode === "sub" ? Qt.lighter(root.colAccent, 1.12) : root.colAccentHover
                            onClicked: { if (AniCli.mode !== "sub") AniCli.toggleMode(); }
                            contentItem: StyledText {
                                id: subTxt
                                horizontalAlignment: Text.AlignHCenter
                                verticalAlignment: Text.AlignVCenter
                                text: "SUB"
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                font.weight: Font.DemiBold
                                color: AniCli.mode === "sub" ? root.colOnAccent : Appearance.colors.colSubtext
                            }
                        }

                        RippleButton {
                            implicitHeight: 26
                            implicitWidth: dubTxt.implicitWidth + 18
                            padding: 0
                            buttonRadius: Appearance.rounding.full
                            colBackground: AniCli.mode === "dub" ? root.colAccent : "transparent"
                            colBackgroundHover: AniCli.mode === "dub" ? Qt.lighter(root.colAccent, 1.12) : root.colAccentHover
                            onClicked: { if (AniCli.mode !== "dub") AniCli.toggleMode(); }
                            contentItem: StyledText {
                                id: dubTxt
                                horizontalAlignment: Text.AlignHCenter
                                verticalAlignment: Text.AlignVCenter
                                text: "DUB"
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                font.weight: Font.DemiBold
                                color: AniCli.mode === "dub" ? root.colOnAccent : Appearance.colors.colSubtext
                            }
                        }
                    }
                }

                Item { Layout.fillWidth: true }

                RippleButton {
                    implicitWidth: 32
                    implicitHeight: 32
                    padding: 0
                    buttonRadius: Appearance.rounding.full
                    colBackground: "transparent"
                    colBackgroundHover: root.colAccentHover
                    onClicked: AniCli.refreshCurrentView()
                    contentItem: MaterialSymbol {
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                        text: "refresh"
                        iconSize: 18
                        color: Appearance.colors.colOnLayer1
                    }
                }

                RippleButton {
                    implicitWidth: 32
                    implicitHeight: 32
                    padding: 0
                    buttonRadius: Appearance.rounding.full
                    colBackground: root.showShortcuts ? root.colAccentSoft : "transparent"
                    colBackgroundHover: root.colAccentHover
                    onClicked: root.showShortcuts = !root.showShortcuts
                    contentItem: MaterialSymbol {
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                        text: "keyboard"
                        iconSize: 18
                        color: root.showShortcuts ? root.colAccent : Appearance.colors.colOnLayer1
                    }
                }
            }
        }

        // ── Main Content Area (Fills Remaining Sidebar) ───────────────
        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true

            // Empty home watermark (only visible when home history is empty)
            ColumnLayout {
                anchors.centerIn: parent
                width: parent.width - 36
                spacing: 12
                opacity: (!root.showShortcuts && AniCli.view === "home" && AniCli.history.length === 0) ? 0.85 : 0
                visible: opacity > 0.01
                Behavior on opacity { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }

                Rectangle {
                    Layout.alignment: Qt.AlignHCenter
                    implicitWidth: 68
                    implicitHeight: 68
                    radius: Appearance.rounding.large
                    color: root.colAccentSoft

                    MaterialSymbol {
                        anchors.centerIn: parent
                        text: "movie"
                        iconSize: 34
                        color: root.colAccent
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 4

                    StyledText {
                        Layout.fillWidth: true
                        horizontalAlignment: Text.AlignHCenter
                        text: Translation.tr("Watch Anime")
                        font.pixelSize: Appearance.font.pixelSize.large
                        font.weight: Font.DemiBold
                        color: Appearance.colors.colOnLayer1
                    }

                    StyledText {
                        Layout.fillWidth: true
                        horizontalAlignment: Text.AlignHCenter
                        text: Translation.tr("Search any title to stream in mpv")
                        font.pixelSize: Appearance.font.pixelSize.small
                        color: Appearance.colors.colSubtext
                        wrapMode: Text.Wrap
                    }
                }
            }

            // HOME VIEW
            ColumnLayout {
                anchors.fill: parent
                visible: AniCli.view === "home" && !root.showShortcuts
                opacity: visible ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
                spacing: 12

                // History header (only when non-empty)
                RowLayout {
                    Layout.fillWidth: true
                    visible: AniCli.history.length > 0
                    spacing: 8

                    StyledText {
                        text: Translation.tr("CONTINUE WATCHING")
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        font.weight: Font.DemiBold
                        font.letterSpacing: 0.8
                        color: Appearance.colors.colSubtext
                    }

                    Rectangle {
                        implicitHeight: 20
                        implicitWidth: Math.max(20, countTxt.implicitWidth + 10)
                        radius: Appearance.rounding.full
                        color: root.colSurfaceLifted
                        StyledText {
                            id: countTxt
                            anchors.centerIn: parent
                            text: `${AniCli.history.length}`
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            font.weight: Font.DemiBold
                            color: Appearance.colors.colOnLayer1
                        }
                    }

                    Item { Layout.fillWidth: true }

                    RippleButton {
                        implicitHeight: 26
                        implicitWidth: clearLbl.implicitWidth + 14
                        padding: 0
                        buttonRadius: Appearance.rounding.full
                        colBackground: root.confirmClearHistory ? root.colAccent : "transparent"
                        colBackgroundHover: root.confirmClearHistory ? Qt.lighter(root.colAccent, 1.12) : root.colAccentHover
                        onClicked: {
                            if (root.confirmClearHistory) {
                                AniCli.clearHistory();
                                root.confirmClearHistory = false;
                            } else {
                                root.confirmClearHistory = true;
                                confirmResetTimer.restart();
                            }
                        }
                        contentItem: StyledText {
                            id: clearLbl
                            horizontalAlignment: Text.AlignHCenter
                            verticalAlignment: Text.AlignVCenter
                            text: root.confirmClearHistory ? Translation.tr("Confirm") : Translation.tr("Clear")
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            font.weight: root.confirmClearHistory ? Font.DemiBold : Font.Normal
                            color: root.confirmClearHistory ? root.colOnAccent : Appearance.colors.colOnLayer1
                        }
                    }
                }

                // History list
                ListView {
                    id: historyList
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    visible: AniCli.history.length > 0
                    clip: true
                    spacing: 8
                    model: AniCli.history

                    delegate: Rectangle {
                        id: histCard
                        required property int index
                        required property var modelData
                        readonly property bool isSelected: AniCli.view === "home" && root.selectedIndex === index

                        width: historyList.width
                        implicitHeight: Math.max(72, histRow.implicitHeight + 20)
                        radius: Appearance.rounding.normal
                        color: isSelected ? root.colSurfaceLifted : root.colSurface
                        border.width: 0

                        Behavior on color { ColorAnimation { duration: 140 } }

                        MouseArea {
                            anchors.fill: parent
                            hoverEnabled: true
                            onPositionChanged: (mouse) => root.updateHoverSelection(this, mouse, histCard.index)
                            onClicked: AniCli.openAnime(histCard.modelData)
                        }

                        RowLayout {
                            id: histRow
                            anchors.fill: parent
                            anchors.leftMargin: 10
                            anchors.rightMargin: 10
                            spacing: 12

                            // Cover thumbnail (uses parsed 4th column from ani-hsts with icon fallback)
                            Rectangle {
                                Layout.preferredWidth: 42
                                Layout.preferredHeight: 56
                                radius: Appearance.rounding.small
                                color: root.colSurfaceLifted
                                clip: true

                                MaterialSymbol {
                                    anchors.centerIn: parent
                                    text: "movie"
                                    iconSize: 20
                                    color: Appearance.colors.colSubtext
                                    visible: coverImg.status !== Image.Ready
                                }

                                Image {
                                    id: coverImg
                                    anchors.fill: parent
                                    source: histCard.modelData.cover || ""
                                    fillMode: Image.PreserveAspectCrop
                                    asynchronous: true
                                    cache: true
                                    visible: status === Image.Ready
                                }
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 5

                                StyledText {
                                    Layout.fillWidth: true
                                    text: histCard.modelData.title
                                    color: Appearance.colors.colOnLayer1
                                    font.pixelSize: Appearance.font.pixelSize.normal
                                    font.weight: Font.Medium
                                    maximumLineCount: 2
                                    wrapMode: Text.Wrap
                                    elide: Text.ElideRight
                                }

                                RowLayout {
                                    spacing: 8
                                    Rectangle {
                                        implicitHeight: 20
                                        implicitWidth: epBadge.implicitWidth + 12
                                        radius: Appearance.rounding.full
                                        color: root.colAccentSoft
                                        StyledText {
                                            id: epBadge
                                            anchors.centerIn: parent
                                            text: `EP ${histCard.modelData.lastEp}`
                                            font.pixelSize: Appearance.font.pixelSize.smaller
                                            font.weight: Font.DemiBold
                                            color: root.colAccent
                                        }
                                    }
                                }
                            }

                            RippleButton {
                                implicitWidth: 36
                                implicitHeight: 36
                                padding: 0
                                buttonRadius: Appearance.rounding.full
                                colBackground: root.colAccent
                                colBackgroundHover: Qt.lighter(root.colAccent, 1.12)
                                onClicked: AniCli.playEpisode(histCard.modelData.id, histCard.modelData.title, histCard.modelData.lastEp)
                                contentItem: MaterialSymbol {
                                    horizontalAlignment: Text.AlignHCenter
                                    verticalAlignment: Text.AlignVCenter
                                    text: "play_arrow"
                                    iconSize: 22
                                    color: root.colOnAccent
                                }
                            }

                            RippleButton {
                                implicitWidth: 30
                                implicitHeight: 30
                                padding: 0
                                buttonRadius: Appearance.rounding.full
                                colBackground: "transparent"
                                colBackgroundHover: root.colAccentHover
                                onClicked: AniCli.removeHistoryItem(histCard.modelData.id)
                                contentItem: MaterialSymbol {
                                    horizontalAlignment: Text.AlignHCenter
                                    verticalAlignment: Text.AlignVCenter
                                    text: "close"
                                    iconSize: 16
                                    color: Appearance.colors.colOnLayer1
                                }
                            }
                        }
                    }
                }

                Item {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    visible: AniCli.history.length === 0
                }
            }

            // SEARCH RESULTS VIEW (no redundant query header bar)
            ColumnLayout {
                anchors.fill: parent
                visible: AniCli.view === "search" && !root.showShortcuts
                opacity: visible ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
                spacing: 8

                ListView {
                    id: searchList
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    visible: AniCli.searchResults.length > 0
                    clip: true
                    spacing: 8
                    model: AniCli.searchResults

                    delegate: Rectangle {
                        id: resultCard
                        required property int index
                        required property var modelData
                        readonly property bool isSelected: AniCli.view === "search" && root.selectedIndex === index
                        readonly property string watchedEp: AniCli.findHistoryEp(modelData.id)

                        width: searchList.width
                        implicitHeight: resultRow.implicitHeight + 24
                        radius: Appearance.rounding.normal
                        color: isSelected ? root.colSurfaceLifted : root.colSurface
                        border.width: 0

                        Behavior on color { ColorAnimation { duration: 140 } }

                        MouseArea {
                            anchors.fill: parent
                            hoverEnabled: true
                            onPositionChanged: (mouse) => root.updateHoverSelection(this, mouse, resultCard.index)
                            onClicked: AniCli.openAnime(resultCard.modelData)
                        }

                        RowLayout {
                            id: resultRow
                            anchors.fill: parent
                            anchors.leftMargin: 14
                            anchors.rightMargin: 12
                            spacing: 10

                            StyledText {
                                Layout.fillWidth: true
                                text: resultCard.modelData.title
                                color: Appearance.colors.colOnLayer1
                                font.pixelSize: Appearance.font.pixelSize.normal
                                font.weight: Font.Medium
                                wrapMode: Text.Wrap
                                maximumLineCount: 2
                                elide: Text.ElideRight
                            }

                            Rectangle {
                                visible: resultCard.watchedEp.length > 0
                                implicitHeight: 22
                                implicitWidth: seenTxt.implicitWidth + 12
                                radius: Appearance.rounding.full
                                color: root.colAccentSoft
                                StyledText {
                                    id: seenTxt
                                    anchors.centerIn: parent
                                    text: `EP ${resultCard.watchedEp}`
                                    font.pixelSize: Appearance.font.pixelSize.smaller
                                    font.weight: Font.DemiBold
                                    color: root.colAccent
                                }
                            }

                            MaterialSymbol {
                                text: "chevron_right"
                                iconSize: 20
                                color: isSelected ? Appearance.colors.colPrimary : Appearance.colors.colSubtext
                            }
                        }
                    }
                }

                // Skeleton loading cards for search view
                Column {
                    id: searchSkeleton
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    visible: AniCli.loading && AniCli.searchResults.length === 0
                    spacing: 8

                    property real pulse: 0.45
                    SequentialAnimation on pulse {
                        running: AniCli.loading && AniCli.view === "search"
                        loops: Animation.Infinite
                        NumberAnimation { to: 0.9; duration: 650; easing.type: Easing.InOutSine }
                        NumberAnimation { to: 0.4; duration: 650; easing.type: Easing.InOutSine }
                    }

                    Repeater {
                        model: 5
                        delegate: Rectangle {
                            required property int index
                            width: searchSkeleton.width
                            height: 54
                            radius: Appearance.rounding.normal
                            color: root.colSurface
                            opacity: searchSkeleton.pulse * (1.0 - index * 0.1)

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 14
                                anchors.rightMargin: 14
                                spacing: 12

                                Rectangle {
                                    Layout.fillWidth: true
                                    Layout.maximumWidth: searchSkeleton.width * (0.55 + (index % 3) * 0.12)
                                    height: 14
                                    radius: 7
                                    color: root.colSurfaceLifted
                                }
                                Item { Layout.fillWidth: true }
                                Rectangle {
                                    width: 16
                                    height: 16
                                    radius: 8
                                    color: root.colSurfaceLifted
                                }
                            }
                        }
                    }
                }

                Item {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    visible: !AniCli.loading && AniCli.searchResults.length === 0

                    ColumnLayout {
                        anchors.centerIn: parent
                        spacing: 8

                        MaterialSymbol {
                            Layout.alignment: Qt.AlignHCenter
                            text: "search_off"
                            iconSize: 28
                            color: Appearance.colors.colSubtext
                        }

                        StyledText {
                            Layout.alignment: Qt.AlignHCenter
                            text: Translation.tr("No results found")
                            color: Appearance.colors.colSubtext
                            font.pixelSize: Appearance.font.pixelSize.small
                        }
                    }
                }
            }

            // EPISODES VIEW
            ColumnLayout {
                anchors.fill: parent
                visible: AniCli.view === "episodes" && !root.showShortcuts
                opacity: visible ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
                spacing: 10

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    RippleButton {
                        implicitWidth: 32
                        implicitHeight: 32
                        padding: 0
                        buttonRadius: Appearance.rounding.full
                        colBackground: root.colSurfaceLifted
                        colBackgroundHover: root.colAccentHover
                        onClicked: AniCli.goBack()
                        contentItem: MaterialSymbol {
                            horizontalAlignment: Text.AlignHCenter
                            verticalAlignment: Text.AlignVCenter
                            text: "arrow_back"
                            iconSize: 18
                            color: Appearance.colors.colOnLayer1
                        }
                    }

                    StyledText {
                        Layout.fillWidth: true
                        text: AniCli.selectedAnime ? AniCli.selectedAnime.title : ""
                        font.pixelSize: Appearance.font.pixelSize.normal
                        font.weight: Font.DemiBold
                        color: Appearance.colors.colOnLayer1
                        elide: Text.ElideRight
                    }
                }

                // Filter input for long series
                Rectangle {
                    Layout.fillWidth: true
                    visible: AniCli.episodes.length > 12
                    implicitHeight: 38
                    radius: Appearance.rounding.small
                    color: episodeFilterField.activeFocus ? root.colAccentSoft : root.colSurfaceLifted
                    border.width: 0

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        anchors.rightMargin: 12
                        spacing: 8

                        MaterialSymbol {
                            text: "tag"
                            iconSize: 16
                            color: Appearance.colors.colSubtext
                        }

                        TextInput {
                            id: episodeFilterField
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            verticalAlignment: TextInput.AlignVCenter
                            color: Appearance.colors.colOnLayer1
                            font.pixelSize: Appearance.font.pixelSize.small
                            selectByMouse: true
                            text: root.episodeFilter
                            onTextChanged: {
                                root.episodeFilter = text;
                                root.selectedIndex = 0;
                            }
                            Keys.onDownPressed: (event) => {
                                if (root.currentItemCount > 0) {
                                    event.accepted = true;
                                    root.selectedIndex = 0;
                                    Qt.callLater(() => {
                                        root.focusBody();
                                        root.ensureVisible();
                                    });
                                }
                            }
                            Keys.onUpPressed: (event) => {
                                if (root.currentItemCount > 0) {
                                    event.accepted = true;
                                    root.selectedIndex = root.currentItemCount - 1;
                                    Qt.callLater(() => {
                                        root.focusBody();
                                        root.ensureVisible();
                                    });
                                }
                            }
                            Keys.onReturnPressed: (event) => {
                                event.accepted = true;
                                Qt.callLater(() => {
                                    root.focusBody();
                                    root.activateSelected();
                                });
                            }
                            Keys.onEnterPressed: (event) => {
                                event.accepted = true;
                                Qt.callLater(() => {
                                    root.focusBody();
                                    root.activateSelected();
                                });
                            }
                            StyledText {
                                anchors.fill: parent
                                verticalAlignment: Text.AlignVCenter
                                text: Translation.tr("Jump to episode...")
                                color: Appearance.colors.colSubtext
                                font.pixelSize: Appearance.font.pixelSize.small
                                visible: episodeFilterField.text.length === 0 && !episodeFilterField.activeFocus
                            }
                        }

                        StyledText {
                            text: `${root.filteredEpisodes.length}`
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            color: Appearance.colors.colSubtext
                        }
                    }
                }

                GridView {
                    id: episodeGrid
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    visible: root.filteredEpisodes.length > 0
                    clip: true
                    readonly property int columns: Math.max(4, Math.floor(width / 64))
                    cellWidth: width / columns
                    cellHeight: 48
                    model: root.filteredEpisodes

                    delegate: Item {
                        id: epCell
                        required property int index
                        required property var modelData
                        readonly property string epStr: String(modelData.ep)
                        readonly property bool isSelected: AniCli.view === "episodes" && root.selectedIndex === index
                        readonly property bool isLastWatched: AniCli.selectedAnime && String(AniCli.selectedAnime.lastEp || "") === epStr
                        readonly property bool isWatched: !isLastWatched && AniCli.isEpisodeWatched(epStr)

                        width: episodeGrid.cellWidth
                        height: episodeGrid.cellHeight

                        Rectangle {
                            anchors.fill: parent
                            anchors.margins: 4
                            radius: Appearance.rounding.small
                            color: isLastWatched
                                ? root.colAccent
                                : (isWatched
                                    ? root.colAccentSoft
                                    : (isSelected ? root.colSurfaceLifted : root.colSurface))
                            border.width: isSelected && (isLastWatched || isWatched) ? 1 : 0
                            border.color: isLastWatched ? root.colOnAccent : root.colAccent

                            Behavior on color { ColorAnimation { duration: 120 } }

                            StyledText {
                                anchors.centerIn: parent
                                text: epCell.epStr
                                font.pixelSize: Appearance.font.pixelSize.normal
                                font.weight: (isLastWatched || isWatched || isSelected) ? Font.DemiBold : Font.Normal
                                color: isLastWatched
                                    ? root.colOnAccent
                                    : (isWatched ? root.colAccent : Appearance.colors.colOnLayer1)
                            }

                            MouseArea {
                                anchors.fill: parent
                                hoverEnabled: true
                                acceptedButtons: Qt.LeftButton | Qt.RightButton
                                onPositionChanged: (mouse) => root.updateHoverSelection(this, mouse, epCell.index)
                                onClicked: (mouse) => {
                                    if (!AniCli.selectedAnime)
                                        return;
                                    if (mouse.button === Qt.RightButton)
                                        AniCli.downloadEpisode(AniCli.selectedAnime.id, AniCli.selectedAnime.title, epCell.epStr);
                                    else
                                        AniCli.playEpisode(AniCli.selectedAnime.id, AniCli.selectedAnime.title, epCell.epStr);
                                }
                            }
                        }
                    }
                }

                // Skeleton grid for episodes loading
                Grid {
                    id: episodeSkeleton
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    visible: AniCli.loading && root.filteredEpisodes.length === 0
                    columns: Math.max(4, Math.floor(width / 64))
                    readonly property real cellW: width / columns

                    property real pulse: 0.45
                    SequentialAnimation on pulse {
                        running: AniCli.loading && AniCli.view === "episodes"
                        loops: Animation.Infinite
                        NumberAnimation { to: 0.9; duration: 650; easing.type: Easing.InOutSine }
                        NumberAnimation { to: 0.4; duration: 650; easing.type: Easing.InOutSine }
                    }

                    Repeater {
                        model: 16
                        delegate: Item {
                            required property int index
                            width: episodeSkeleton.cellW
                            height: 48
                            Rectangle {
                                anchors.fill: parent
                                anchors.margins: 4
                                radius: Appearance.rounding.small
                                color: root.colSurfaceLifted
                                opacity: episodeSkeleton.pulse * (1.0 - Math.floor(index / 4) * 0.14)
                            }
                        }
                    }
                }

                // Empty state for episodes view
                Item {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    visible: !AniCli.loading && root.filteredEpisodes.length === 0

                    ColumnLayout {
                        anchors.centerIn: parent
                        spacing: 8

                        MaterialSymbol {
                            Layout.alignment: Qt.AlignHCenter
                            text: "search_off"
                            iconSize: 28
                            color: Appearance.colors.colSubtext
                        }

                        StyledText {
                            Layout.alignment: Qt.AlignHCenter
                            text: root.episodeFilter.trim().length > 0
                                ? Translation.tr("No matching episodes")
                                : Translation.tr("No episodes found")
                            font.pixelSize: Appearance.font.pixelSize.small
                            color: Appearance.colors.colSubtext
                        }
                    }
                }

                // Subtle action hint row
                StyledText {
                    Layout.fillWidth: true
                    visible: root.filteredEpisodes.length > 0
                    horizontalAlignment: Text.AlignHCenter
                    text: Translation.tr("Click to play · Right-click to download")
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: Appearance.colors.colSubtext
                    opacity: 0.75
                }
            }

            // SHORTCUTS SHEET (opaque full-size, zero overlap)
            Rectangle {
                anchors.fill: parent
                visible: root.showShortcuts
                opacity: root.showShortcuts ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
                radius: Appearance.rounding.normal
                color: Appearance.colors.colLayer0
                border.width: 0

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 18
                    spacing: 14

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8
                        MaterialSymbol {
                            text: "keyboard"
                            iconSize: 22
                            color: Appearance.colors.colPrimary
                        }
                        StyledText {
                            text: Translation.tr("Shortcuts")
                            font.pixelSize: Appearance.font.pixelSize.large
                            font.weight: Font.DemiBold
                            color: Appearance.colors.colOnLayer1
                        }
                        Item { Layout.fillWidth: true }
                        RippleButton {
                            implicitWidth: 32
                            implicitHeight: 32
                            padding: 0
                            buttonRadius: Appearance.rounding.full
                            colBackground: "transparent"
                            colBackgroundHover: root.colAccentHover
                            onClicked: root.showShortcuts = false
                            contentItem: MaterialSymbol {
                                horizontalAlignment: Text.AlignHCenter
                                verticalAlignment: Text.AlignVCenter
                                text: "close"
                                iconSize: 18
                                color: Appearance.colors.colOnLayer1
                            }
                        }
                    }

                    GridLayout {
                        Layout.fillWidth: true
                        columns: 2
                        columnSpacing: 18
                        rowSpacing: 12

                        KeyboardKey { key: "/  Ctrl+F" }
                        StyledText { text: Translation.tr("Search"); font.pixelSize: Appearance.font.pixelSize.normal; color: Appearance.colors.colOnLayer1 }

                        KeyboardKey { key: "↑ / ↓" }
                        StyledText { text: Translation.tr("Navigate"); font.pixelSize: Appearance.font.pixelSize.normal; color: Appearance.colors.colOnLayer1 }

                        KeyboardKey { key: "← / →" }
                        StyledText { text: Translation.tr("Episode grid"); font.pixelSize: Appearance.font.pixelSize.normal; color: Appearance.colors.colOnLayer1 }

                        KeyboardKey { key: "Enter" }
                        StyledText { text: Translation.tr("Open / Play selected"); font.pixelSize: Appearance.font.pixelSize.normal; color: Appearance.colors.colOnLayer1 }

                        KeyboardKey { key: "Esc / Backspace" }
                        StyledText { text: Translation.tr("Back"); font.pixelSize: Appearance.font.pixelSize.normal; color: Appearance.colors.colOnLayer1 }
                    }

                    Item { Layout.fillHeight: true }
                }
            }
        }
    }

    // ── Centered Event Pop-up Toast (Short Text, No Icons, Simple Fade) ──
    Rectangle {
        id: eventToast
        readonly property bool active: AniCli.statusText.length > 0 || AniCli.errorText.length > 0
        readonly property string currentText: AniCli.errorText.length > 0
            ? AniCli.errorText
            : AniCli.statusText

        property string displayText: ""

        onCurrentTextChanged: {
            if (currentText.length > 0)
                displayText = currentText;
        }

        anchors {
            horizontalCenter: parent.horizontalCenter
            bottom: parent.bottom
            bottomMargin: 16
        }
        width: Math.min(parent.width - 28, toastLbl.implicitWidth + 28)
        implicitHeight: toastLbl.implicitHeight + 14
        radius: Appearance.rounding.full
        color: root.colSurfaceLifted
        border.width: 1
        border.color: Qt.rgba(root.colAccent.r, root.colAccent.g, root.colAccent.b, 0.4)
        opacity: active ? 1 : 0
        visible: opacity > 0.01

        Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

        StyledText {
            id: toastLbl
            anchors.centerIn: parent
            width: Math.min(implicitWidth, root.width - 56)
            text: eventToast.displayText
            color: Appearance.colors.colOnLayer1
            font.pixelSize: Appearance.font.pixelSize.small
            maximumLineCount: 1
            elide: Text.ElideRight
        }
    }
}
