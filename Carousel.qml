import QtQuick
import Qt.labs.folderlistmodel
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick.Effects

// Standalone wallpaper carousel wired to config.json, cache.sh and commands.sh.
Item {
    id: root

    // ── Public surface (used by shell.qml) ───────────────────────────────────
    property string defaultWallpaperFolder: ""
    property string currentWallpaperPath: ""   // full path; used to highlight current item on open
    property var cfg: ({})                     // presentation/behaviour tuning

    signal wallpaperPicked(string fullPath, string screenName)

    readonly property bool overlayVisible: overlay.visible

    readonly property string _namespace: "quickshell:wallpaperCarousel"
    readonly property string _homeDir: Quickshell.env("HOME") || ""

    function _expandPath(p) {
        let s = (p ?? "").trim();
        if (!s || !root._homeDir) return s;
        if (s === "~") return root._homeDir;
        if (s.startsWith("~/")) return root._homeDir + s.slice(1);
        return s.replace(/\$\{HOME\}|\$HOME/g, root._homeDir);
    }

    // ── Derived settings with defaults ────────────────────────────────────────
    readonly property string wallpaperFolder: {
        const ov = _expandPath(cfg.wallpaperDirectory);
        return ov || _expandPath(defaultWallpaperFolder);
    }

    // Cached-thumbnail folder (produced by cache.sh). Falls back to originals if missing.
    readonly property string cachePath: _expandPath(cfg.cachePath).replace(/\/+$/, "")

    function _thumbUrl(fileUrl) {
        if (!root.cachePath) return fileUrl;
        const name = fileUrl.toString().split('/').pop();
        return "file://" + root.cachePath + "/" + name;
    }

    readonly property string _carouselMode: cfg.carouselMode ?? "wrap"
    readonly property bool _isInfinite: _carouselMode === "infinite"
    readonly property bool _wrapsIndex: _carouselMode !== "standard"
    on_CarouselModeChanged: if (_initialSyncDone) Qt.callLater(_syncStableModel)

    readonly property var _currentView: (_isInfinite && !carousel.searchActive) ? pathView : listView
    readonly property string wallpaperFolderUrl: "file://" + wallpaperFolder

    // ── Folder cache ──────────────────────────────────────────────────────────
    property var _folderCache: ({})
    property bool _initialSyncDone: false

    readonly property var _nameFilters: [
        "*.jpg", "*.jpeg", "*.png", "*.webp", "*.gif",
        "*.bmp", "*.jxl", "*.avif", "*.heif", "*.exr"
    ]

    onWallpaperFolderUrlChanged: {
        modelSyncTimer.stop();
        const cached = _folderCache[wallpaperFolder];
        if (cached) {
            _populateStableModel(cached);
            carousel.tryFocus();
        } else {
            stableModel.clear();
        }
        root._initialSyncDone = false;
    }

    ListModel { id: stableModel }
    ListModel { id: filteredModel }

    Timer {
        id: modelSyncTimer
        interval: 1500
        onTriggered: root._syncStableModel()
    }

    FolderListModel {
        id: folderModel
        folder: root.wallpaperFolderUrl
        nameFilters: root._nameFilters
        showDirs: false
        sortField: FolderListModel.Name

        onStatusChanged: {
            if (status === FolderListModel.Ready && !root._initialSyncDone) {
                root._syncStableModel();
                root._initialSyncDone = true;
            }
        }
        onCountChanged: {
            if (root._initialSyncDone)
                modelSyncTimer.restart();
        }
    }

    function _readFolderModel(model) {
        var entries = [];
        for (var i = 0; i < model.count; i++)
            entries.push({
                fileName: model.get(i, "fileName"),
                fileUrl:  model.get(i, "fileUrl").toString()
            });
        return entries;
    }

    function _populateStableModel(entries) {
        const activeView = root._currentView;
        const savedIndex = activeView.currentIndex;
        const savedFile = (savedIndex >= 0 && savedIndex < stableModel.count)
            ? stableModel.get(savedIndex).fileName : "";

        stableModel.clear();
        for (let i = 0; i < entries.length; i++)
            stableModel.append(entries[i]);

        if (root._isInfinite && entries.length > 0) {
            const viewWidth = pathView.width > 0 ? pathView.width : 2560;
            const minCount = Math.ceil(viewWidth / carousel.itemWidth) + 6;
            const baseCount = entries.length;
            const targetCount = baseCount * Math.ceil(minCount / baseCount);
            while (stableModel.count < targetCount) {
                for (let i = 0; i < baseCount && stableModel.count < targetCount; i++)
                    stableModel.append(entries[i]);
            }
        }

        if (savedFile) {
            for (let i = 0; i < stableModel.count; i++) {
                if (stableModel.get(i).fileName === savedFile) {
                    activeView.currentIndex = i;
                    break;
                }
            }
        }
    }

    function _syncStableModel() {
        const entries = _readFolderModel(folderModel);
        root._folderCache[root.wallpaperFolder] = entries;
        _populateStableModel(entries);
        _applySearch();
        carousel.tryFocus();
    }

    function _applySearch() {
        const text = carousel._searchText.toLowerCase();
        const allEntries = root._folderCache[root.wallpaperFolder] || [];
        filteredModel.clear();
        const entries = text.length === 0
            ? allEntries
            : allEntries.filter(e => e.fileName.toLowerCase().indexOf(text) !== -1);
        for (let i = 0; i < entries.length; i++)
            filteredModel.append(entries[i]);
        if (filteredModel.count > 0 && carousel.searchActive) {
            listView.currentIndex = 0;
            listView.positionViewAtIndex(0, ListView.Center);
        }
    }

    // ── Public API ────────────────────────────────────────────────────────────
    function toggle() {
        if (overlay.visible) close(); else open();
    }

    function open() {
        carousel.initialFocusSet = false;
        overlay.visible = true;
        searchInput.text = "";
        carousel.searchVisible = false;
        carousel.tryFocus();
        Qt.callLater(() => root._currentView.forceActiveFocus());
    }

    function close() {
        overlay.visible = false;
    }

    function cycle(direction: int): string {
        const v = root._currentView;
        if (!overlay.visible) {
            open();
            return "opened:" + v.currentIndex;
        }
        if (direction > 0) v.incrementCurrentIndex();
        else v.decrementCurrentIndex();
        return "index:" + v.currentIndex;
    }

    // ── IPC (generic Quickshell IpcHandler — usable from any keybind setup) ───
    IpcHandler {
        target: "wallpaperCarousel"
        function toggle(): string   { root.toggle(); return overlay.visible ? "opened" : "closed"; }
        function open(): string     { if (!overlay.visible) root.open(); return "opened"; }
        function close(): string    { if (overlay.visible) root.close(); return "closed"; }
        function cycleNext(): string     { return root.cycle(+1); }
        function cyclePrevious(): string { return root.cycle(-1); }
    }

    // ── Fullscreen overlay window ─────────────────────────────────────────────
    PanelWindow {
        id: overlay
        visible: false
        color: "transparent"

        WlrLayershell.namespace: root._namespace
        WlrLayershell.layer: WlrLayershell.Overlay
        WlrLayershell.exclusiveZone: -1
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

        anchors { top: true; left: true; right: true; bottom: true }

        Rectangle {
            anchors.fill: parent
            color: "#CC000000"
            opacity: overlay.visible ? carousel.overlayOpacity / 100 : 0
            Behavior on opacity { NumberAnimation { duration: 150 } }
        }

        MouseArea {
            anchors.fill: parent
            enabled: overlay.visible && carousel.confirmingIndex < 0
            onClicked: root.close()
        }

        // ── Carousel ──────────────────────────────────────────────────────────
        Item {
            id: carousel
            anchors.fill: parent
            opacity: overlay.visible ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: 150 } }

            property bool initialFocusSet: false
            property string _searchText: ""
            readonly property bool searchActive: _searchText.length > 0
            property bool searchVisible: false

            function tryFocus() {
                if (initialFocusSet) return;

                let targetIndex = 0;
                const currentFile = (root.currentWallpaperPath || "").split('/').pop();
                if (currentFile && stableModel.count > 0) {
                    for (let i = 0; i < stableModel.count; i++) {
                        if (stableModel.get(i).fileName === currentFile) {
                            targetIndex = i;
                            break;
                        }
                    }
                }

                const v = root._currentView;
                if (v.count > 0) {
                    const safeIndex = Math.min(targetIndex, v.count - 1);
                    v.currentIndex = safeIndex;
                    if (!root._isInfinite)
                        v.positionViewAtIndex(safeIndex, ListView.Center);
                    initialFocusSet = true;
                }

                carousel.heldIndex = -1;
                if (carousel.enableHoldExpand)
                    holdTimer.start();
            }

            readonly property int itemWidth:    parseInt(root.cfg.itemWidth)  || 300
            readonly property int itemHeight:   parseInt(root.cfg.itemHeight) || 420
            readonly property int borderWidth:  (root.cfg.borderWidth  !== undefined) ? parseInt(root.cfg.borderWidth)  : 6
            readonly property color borderColor: (root.cfg.borderColor && root.cfg.borderColor.length > 0) ? root.cfg.borderColor : "#99FFFFFF"
            readonly property int overlayOpacity: (root.cfg.overlayOpacity !== undefined) ? parseInt(root.cfg.overlayOpacity) : 80
            readonly property int cornerRadius: (root.cfg.cornerRadius !== undefined) ? parseInt(root.cfg.cornerRadius) : 0
            readonly property bool enableRounding: cornerRadius > 0
            readonly property real skewFactor: -0.35
            readonly property int _baseWallpaperCount: folderModel.count

            readonly property real selectedScale: {
                let val = (root.cfg.selectedScale !== undefined) ? parseFloat(root.cfg.selectedScale) : 108;
                return val > 10 ? val / 100.0 : val;
            }
            readonly property bool expandSelected: !!(root.cfg.expandSelected === true || root.cfg.expandSelected === "true")
            readonly property real expandMultiplier: ((root.cfg.expandMultiplier !== undefined) ? parseInt(root.cfg.expandMultiplier) : 120) / 100.0
            readonly property real expandHeightMultiplier: ((root.cfg.expandHeightMultiplier !== undefined) ? parseInt(root.cfg.expandHeightMultiplier) : 100) / 100.0
            readonly property real selectedItemWidth: expandSelected ? Math.round(itemWidth * expandMultiplier) : itemWidth
            readonly property real selectedItemHeight: expandSelected ? Math.round(itemHeight * expandHeightMultiplier) : itemHeight
            readonly property bool enableHoldExpand: !!(root.cfg.enableHoldExpand === true || root.cfg.enableHoldExpand === "true")
            readonly property real holdExpandRatio: ((root.cfg.holdExpandRatio !== undefined) ? parseFloat(root.cfg.holdExpandRatio) : 35.0) / 100.0
            readonly property int holdDelay: (root.cfg.holdDelay !== undefined) ? parseInt(root.cfg.holdDelay) : 1500

            readonly property size _normalSourceSize: Qt.size(Math.round(expandSelected ? selectedItemWidth : itemWidth), Math.round(expandSelected ? selectedItemHeight : itemHeight))
            readonly property size _heldSourceSize: Qt.size(Math.max(1, Math.round(width * holdExpandRatio)), Math.max(1, Math.round(height * holdExpandRatio)))

            function handleKey(event, view, isListView) {
                if (carousel.confirmingIndex >= 0) { event.accepted = true; return; }
                if (event.key === Qt.Key_Escape) {
                    root.close(); event.accepted = true;
                } else if (event.key === Qt.Key_F && (event.modifiers & Qt.ControlModifier)) {
                    carousel.searchVisible = true;
                    searchInput.forceActiveFocus();
                    event.accepted = true;
                } else if (event.key === Qt.Key_Left || event.key === Qt.Key_H) {
                    if (isListView && view.currentIndex <= 0) {
                        if (root._wrapsIndex && view.count > 0) view.currentIndex = view.count - 1;
                    } else {
                        view.decrementCurrentIndex();
                    }
                    event.accepted = true;
                } else if (event.key === Qt.Key_Right || event.key === Qt.Key_L) {
                    if (isListView && view.currentIndex >= view.count - 1) {
                        if (root._wrapsIndex && view.count > 0) view.currentIndex = 0;
                    } else {
                        view.incrementCurrentIndex();
                    }
                    event.accepted = true;
                } else if (isListView && event.key === Qt.Key_Home) {
                    view.currentIndex = 0; event.accepted = true;
                } else if (isListView && event.key === Qt.Key_End) {
                    view.currentIndex = view.count - 1; event.accepted = true;
                } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                    if (view.currentItem) view.currentItem.pickWallpaper();
                    event.accepted = true;
                }
            }

            property int heldIndex: -1

            Timer {
                id: holdTimer
                interval: carousel.holdDelay
                onTriggered: {
                    if (carousel.enableHoldExpand)
                        carousel.heldIndex = root._currentView.currentIndex;
                }
            }

            property int confirmingIndex: -1

            function confirmPick(idx, path) {
                confirmingIndex = idx;
                confirmTimer.start();
                if (path) {
                    const screenName = overlay.screen ? overlay.screen.name : "";
                    root.wallpaperPicked(path, screenName);
                }
            }

            Timer {
                id: confirmTimer
                interval: 300
                onTriggered: {
                    carousel.confirmingIndex = -1;
                    root.close();
                }
            }

            // ── Shared delegate ───────────────────────────────────────────────
            Component {
                id: carouselDelegate

                Item {
                    id: delegateRoot
                    width: carousel.itemWidth
                    height: carousel.itemHeight
                    anchors.verticalCenter: parent ? parent.verticalCenter : undefined

                    required property int index
                    required property string fileName
                    required property string fileUrl

                    readonly property bool _effectivelyInfinite: root._isInfinite && !carousel.searchActive

                    readonly property bool isCurrent: _effectivelyInfinite ? PathView.isCurrentItem : ListView.isCurrentItem

                    readonly property int distFromCenter: {
                        if (_effectivelyInfinite) {
                            const n = stableModel.count;
                            if (n <= 1) return 0;
                            const d = Math.abs(index - pathView.currentIndex);
                            return Math.min(d, n - d);
                        }
                        return Math.abs(index - listView.currentIndex);
                    }

                    readonly property real falloff: 1.0 / (1.0 + distFromCenter * distFromCenter)

                    readonly property real _dupeFade: {
                        if (!_effectivelyInfinite) return 1.0;
                        const base = carousel._baseWallpaperCount;
                        if (base <= 0 || base >= stableModel.count) return 1.0;
                        const n = stableModel.count;
                        const cur = pathView.currentIndex;
                        const wpOffset = ((index % base) - (cur % base) + base) % base;
                        const leftCount  = Math.floor(base / 2);
                        const rightCount = Math.floor((base - 1) / 2);
                        let target;
                        if (wpOffset === 0)
                            target = cur;
                        else if (wpOffset <= rightCount)
                            target = (cur + wpOffset) % n;
                        else if (base - wpOffset <= leftCount)
                            target = (cur - (base - wpOffset) + n) % n;
                        else
                            return 0.0;
                        return index === target ? 1.0 : 0.0;
                    }

                    z: carousel.confirmingIndex === index ? 100 : isCurrent ? 10 : Math.max(1, 10 - distFromCenter)

                    function pickWallpaper() {
                        if (carousel.confirmingIndex >= 0) return;
                        carousel.confirmPick(index, root.wallpaperFolder + "/" + fileName);
                    }

                    MouseArea {
                        id: delegateMouseArea
                        x: carousel.skewFactor * carousel.itemHeight / 2
                        width: parent.width
                        height: parent.height
                        hoverEnabled: true
                        onClicked: delegateRoot.pickWallpaper()
                    }

                    readonly property real extraSpace:     carousel.selectedItemWidth - carousel.itemWidth
                    readonly property real heldExtraSpace: carousel.width * carousel.holdExpandRatio - carousel.itemWidth

                    readonly property real visualXOffset: {
                        if (!carousel.expandSelected && carousel.heldIndex < 0) return 0;
                        if (carousel.heldIndex === index) return 0;
                        if (distFromCenter === 0) return 0;
                        const space = (carousel.heldIndex >= 0) ? heldExtraSpace : extraSpace;
                        let signedDist = 0;
                        if (_effectivelyInfinite) {
                            let d = index - pathView.currentIndex;
                            const h = stableModel.count / 2;
                            if (d > h) d -= stableModel.count;
                            else if (d < -h) d += stableModel.count;
                            signedDist = d;
                        } else {
                            signedDist = index - listView.currentIndex;
                        }
                        return signedDist > 0 ? (space / 2) : -(space / 2);
                    }

                    Item {
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.horizontalCenterOffset: visualXOffset

                        readonly property bool isConfirmed: carousel.confirmingIndex === delegateRoot.index
                        readonly property bool isHeld: carousel.heldIndex === delegateRoot.index

                        width:  isHeld ? (carousel.width  * carousel.holdExpandRatio) : ((carousel.expandSelected && isCurrent) ? carousel.selectedItemWidth : carousel.itemWidth)
                        height: isHeld ? (carousel.height * carousel.holdExpandRatio) : ((carousel.expandSelected && isCurrent) ? carousel.selectedItemHeight : parent.height)

                        Behavior on anchors.horizontalCenterOffset { NumberAnimation { duration: 400; easing.type: Easing.InOutCubic } }
                        Behavior on width  { NumberAnimation { duration: 400; easing.type: Easing.InOutCubic } }
                        Behavior on height { NumberAnimation { duration: 400; easing.type: Easing.InOutCubic } }

                        readonly property bool isOtherConfirming: carousel.confirmingIndex >= 0 && !isConfirmed
                        readonly property bool isHovered: delegateMouseArea.containsMouse && carousel.confirmingIndex < 0

                        readonly property real baseScale:  0.70
                        readonly property real scaleRange: carousel.selectedScale - baseScale

                        scale:   isConfirmed ? 1.6 : isOtherConfirming ? (baseScale + scaleRange * delegateRoot.falloff) * 0.8 : isHovered ? baseScale + (scaleRange + 0.20) * delegateRoot.falloff : baseScale + scaleRange * delegateRoot.falloff
                        opacity: (isConfirmed ? 0.0 : isOtherConfirming ? 0.0 : isHovered ? 1.0 : 0.1 + 0.9 * delegateRoot.falloff) * delegateRoot._dupeFade

                        Behavior on scale   { NumberAnimation { duration: 300; easing.type: Easing.OutBack } }
                        Behavior on opacity { NumberAnimation { duration: 300 } }

                        transform: Matrix4x4 {
                            property real s: carousel.skewFactor
                            matrix: Qt.matrix4x4(1, s, 0, 0,  0, 1, 0, 0,  0, 0, 1, 0,  0, 0, 0, 1)
                        }

                        Item {
                            anchors.fill: parent

                            Rectangle {
                                id: cornerMask
                                width: parent.width; height: parent.height
                                radius: carousel.cornerRadius
                                visible: false
                                layer.enabled: carousel.enableRounding
                            }

                            layer.enabled: carousel.enableRounding
                            layer.effect: MultiEffect {
                                maskEnabled: true
                                maskSource: cornerMask
                                maskSpreadAtMin: 1.0
                                maskThresholdMin: 0.5
                            }

                            // Frosted glass border tinted from the wallpaper without decoding the image twice.
                            Item {
                                anchors.fill: parent
                                clip: true
                                visible: carousel.borderWidth > 0 && innerImage.status === Image.Ready

                                layer.enabled: carousel.borderWidth > 0 && innerImage.status === Image.Ready
                                layer.effect: MultiEffect {
                                    blurEnabled: true
                                    blur: 0.5
                                    blurMax: 24
                                    saturation: 0.20
                                    brightness: -0.10
                                }

                                ShaderEffectSource {
                                    id: borderSource
                                    anchors.fill: parent
                                    sourceItem: innerImage
                                    hideSource: false
                                    live: false
                                    scale: 2.0
                                    transformOrigin: Item.Center
                                }
                            }

                            Rectangle {
                                anchors.fill: parent
                                visible: carousel.borderWidth > 0 && innerImage.status === Image.Ready
                                gradient: Gradient {
                                    orientation: Gradient.Vertical
                                    GradientStop { position: 0.00; color: "#28FFFFFF" }
                                    GradientStop { position: 0.28; color: "#0CFFFFFF" }
                                    GradientStop { position: 0.72; color: "#12000000" }
                                    GradientStop { position: 1.00; color: "#24000000" }
                                }
                            }

                            Item {
                                anchors.fill: parent
                                anchors.margins: carousel.borderWidth
                                visible: innerImage.status === Image.Ready

                                Rectangle { anchors.fill: parent; color: "black" }
                                clip: true

                                Image {
                                    id: innerImage
                                    anchors.centerIn: parent
                                    anchors.horizontalCenterOffset: -50
                                    width: parent.width + (parent.height * Math.abs(carousel.skewFactor)) + 50
                                    height: parent.height
                                    fillMode: Image.PreserveAspectCrop

                                    readonly property string _thumbPath: root._thumbUrl(delegateRoot.fileUrl)
                                    property bool _usingFallback: false
                                    property bool _reloading: false
                                    property int _retryCount: 0

                                    on_ThumbPathChanged: {
                                        _usingFallback = false;
                                        _retryCount = 0;
                                    }

                                    source: _reloading ? "" : (_usingFallback ? delegateRoot.fileUrl : _thumbPath)
                                    sourceSize: (carousel.heldIndex === delegateRoot.index) ? carousel._heldSourceSize : carousel._normalSourceSize
                                    asynchronous: true
                                    cache: true

                                    transform: Matrix4x4 {
                                        property real s: -carousel.skewFactor
                                        matrix: Qt.matrix4x4(1, s, 0, 0,  0, 1, 0, 0,  0, 0, 1, 0,  0, 0, 0, 1)
                                    }

                                    // Retry briefly while cache.sh generates the thumbnail, then fall back to the original.
                                    Timer {
                                        id: thumbRetryTimer
                                        interval: 800
                                        repeat: false
                                        onTriggered: {
                                            if (!overlay.visible || innerImage._usingFallback) return;
                                            innerImage._reloading = true;
                                            Qt.callLater(() => { innerImage._reloading = false; });
                                        }
                                    }

                                    onStatusChanged: {
                                        if (status === Image.Ready) {
                                            borderSource.scheduleUpdate();
                                        } else if (status === Image.Error && root.cachePath && !_usingFallback && !_reloading) {
                                            if (_retryCount < 8) {
                                                _retryCount++;
                                                thumbRetryTimer.start();
                                            } else {
                                                _usingFallback = true;
                                            }
                                        }
                                    }

                                    Text {
                                        anchors.centerIn: parent
                                        visible: innerImage.status === Image.Error && root.cachePath && !innerImage._usingFallback
                                        text: "Caching…"
                                        color: "#BBBBBB"
                                        font.pixelSize: 14
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // ── PathView — looping ────────────────────────────────────────────
            PathView {
                id: pathView
                anchors.fill: parent
                visible: root._isInfinite && !carousel.searchActive

                model: (root._isInfinite && !carousel.searchActive) ? stableModel : null
                delegate: carouselDelegate

                pathItemCount: Math.max(1, Math.min(stableModel.count, Math.ceil(width / carousel.itemWidth) + 6))
                cacheItemCount: 4

                preferredHighlightBegin: 0.5
                preferredHighlightEnd: 0.5
                highlightRangeMode: PathView.StrictlyEnforceRange

                highlightMoveDuration: carousel.initialFocusSet ? 150 : 0
                movementDirection: PathView.Shortest

                focus: root._isInfinite && !carousel.searchVisible && overlay.visible

                Keys.onPressed: event => carousel.handleKey(event, pathView, false)

                onCountChanged: carousel.tryFocus()
                onCurrentIndexChanged: {
                    carousel.heldIndex = -1;
                    if (carousel.enableHoldExpand)
                        holdTimer.restart();
                }

                readonly property real _pathLen: pathItemCount * carousel.itemWidth
                readonly property real _pathX0:  (width - _pathLen) / 2
                path: Path {
                    startX: pathView._pathX0
                    startY: pathView.height / 2 - carousel.itemHeight / 2
                    PathLine {
                        x: pathView._pathX0 + pathView._pathLen
                        y: pathView.height / 2 - carousel.itemHeight / 2
                    }
                }
            }

            // ── ListView — wrap / standard ────────────────────────────────────
            ListView {
                id: listView
                anchors.fill: parent
                visible: !root._isInfinite || carousel.searchActive

                model: carousel.searchActive ? filteredModel : (root._isInfinite ? null : stableModel)
                delegate: carouselDelegate

                spacing: 0
                orientation: ListView.Horizontal
                clip: false
                cacheBuffer: carousel.itemWidth * 3

                highlightRangeMode: ListView.StrictlyEnforceRange
                preferredHighlightBegin: (width / 2) - (carousel.itemWidth / 2)
                preferredHighlightEnd:   (width / 2) + (carousel.itemWidth / 2)

                highlightMoveDuration: carousel.initialFocusSet ? 150 : 0

                focus: !root._isInfinite && !carousel.searchVisible && overlay.visible

                Keys.onPressed: event => carousel.handleKey(event, listView, true)

                onCountChanged: carousel.tryFocus()
                onCurrentIndexChanged: {
                    carousel.heldIndex = -1;
                    if (carousel.enableHoldExpand)
                        holdTimer.restart();
                }
            }
        }

        // ── Search bar ────────────────────────────────────────────────────────
        Item {
            id: searchBar
            visible: carousel.searchVisible
            anchors.top: parent.top
            anchors.topMargin: 24
            anchors.horizontalCenter: parent.horizontalCenter
            width: searchBox.width
            height: searchBox.height
            z: 200

            MouseArea {
                anchors.fill: parent
            }

            Rectangle {
                id: searchBox
                width: 360
                height: 40
                radius: 8
                color: "#BB000000"
                border.color: searchInput.activeFocus ? "#AAFFFFFF" : "#44FFFFFF"
                border.width: 1

                Behavior on border.color { ColorAnimation { duration: 150 } }

                Text {
                    anchors.fill: parent
                    anchors.leftMargin: 12
                    anchors.rightMargin: 12
                    verticalAlignment: Text.AlignVCenter
                    text: "Search wallpapers..."
                    color: "#55FFFFFF"
                    font.pixelSize: 15
                    visible: searchInput.text.length === 0
                }

                TextInput {
                    id: searchInput
                    anchors.fill: parent
                    anchors.leftMargin: 12
                    anchors.rightMargin: 12
                    verticalAlignment: TextInput.AlignVCenter
                    color: "white"
                    font.pixelSize: 15
                    clip: true

                    onTextChanged: {
                        carousel._searchText = text;
                        root._applySearch();
                    }

                    Keys.onPressed: event => {
                        if (event.key === Qt.Key_Escape) {
                            if (text.length > 0) {
                                text = "";
                            } else {
                                carousel.searchVisible = false;
                                root._currentView.forceActiveFocus();
                            }
                            event.accepted = true;
                        } else if (event.key === Qt.Key_Left) {
                            root._currentView.decrementCurrentIndex();
                            event.accepted = true;
                        } else if (event.key === Qt.Key_Right) {
                            root._currentView.incrementCurrentIndex();
                            event.accepted = true;
                        } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                            const v = root._currentView;
                            if (v.currentItem) v.currentItem.pickWallpaper();
                            event.accepted = true;
                        }
                    }
                }
            }
        }

        // ── Invalid configured directory ─────────────────────────────────────
        Column {
            anchors.centerIn: parent
            spacing: 12
            visible: overlay.visible && root.wallpaperFolder && folderModel.status !== FolderListModel.Ready

            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: "Directory not found"
                font.pixelSize: 24; font.bold: true; color: "white"
            }
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: "The configured directory '" + root.wallpaperFolder + "' does not exist.\nCheck \"wallpaper_path\" in config.json."
                font.pixelSize: 14; color: "#BBBBBB"; horizontalAlignment: Text.AlignHCenter; lineHeight: 1.4
            }
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: "Press Escape to close"
                font.pixelSize: 12; color: "#888888"
            }
        }

        // ── Empty folder ──────────────────────────────────────────────────────
        Column {
            anchors.centerIn: parent
            spacing: 12
            visible: overlay.visible && folderModel.status === FolderListModel.Ready && folderModel.count === 0

            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: "No images found in wallpaper folder"
                font.pixelSize: 24; font.bold: true; color: "white"
            }
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: "The folder '" + root.wallpaperFolder + "' is empty.\nAdd images or change \"wallpaper_path\" in config.json."
                font.pixelSize: 14; color: "#BBBBBB"; horizontalAlignment: Text.AlignHCenter; lineHeight: 1.4
            }
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: "Press Escape to close"
                font.pixelSize: 12; color: "#888888"
            }
        }
    }
}
