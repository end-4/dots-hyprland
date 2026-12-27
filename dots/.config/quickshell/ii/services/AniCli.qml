pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.modules.common.functions

Singleton {
    id: root

    readonly property string helperScript: FileUtils.trimFileProtocol(Quickshell.shellPath("scripts/anime/ani-cli-helper.sh"))

    // Reactive state
    property var history: []
    property var searchResults: []
    property var episodes: []
    property var selectedAnime: null
    property string lastQuery: ""

    // View: "home" | "search" | "episodes"
    property string view: "home"

    // Playback options
    property string mode: "sub" // "sub" | "dub"

    // Status feedback
    property bool loading: false
    property string loadingText: ""
    property string statusText: ""
    property string errorText: ""
    property bool busyPlaying: false

    property var lastPlayed: null

    signal historyUpdated()
    signal searchCompleted()
    signal episodesLoaded()
    signal playbackStarted(string title, string ep, string quality)
    signal downloadStarted(string title, string ep, string quality)

    function clearMessages() {
        root.statusText = "";
        root.errorText = "";
    }

    function setStatus(msg) {
        root.errorText = "";
        root.statusText = msg;
        statusClearTimer.restart();
    }

    function setError(msg) {
        root.statusText = "";
        root.errorText = msg;
        statusClearTimer.restart();
    }

    Timer {
        id: statusClearTimer
        interval: 4500
        onTriggered: {
            root.statusText = "";
            root.errorText = "";
        }
    }

    function toggleMode() {
        root.mode = root.mode === "sub" ? "dub" : "sub";
        root.setStatus(root.mode.toUpperCase());
    }

    function findHistoryEp(animeId) {
        for (let i = 0; i < root.history.length; i++) {
            if (root.history[i].id === animeId)
                return String(root.history[i].lastEp);
        }
        return "";
    }

    function findWatchedEps(animeId) {
        for (let i = 0; i < root.history.length; i++) {
            if (root.history[i].id === animeId && Array.isArray(root.history[i].watchedEps))
                return root.history[i].watchedEps.map(e => String(e));
        }
        return [];
    }

    function isEpisodeWatched(ep) {
        if (!root.selectedAnime || !Array.isArray(root.selectedAnime.watchedEps))
            return false;
        return root.selectedAnime.watchedEps.indexOf(String(ep)) !== -1;
    }

    function refreshHistory() {
        if (historyProc.running)
            historyProc.running = false;
        historyProc.command = [root.helperScript, "history"];
        historyProc.running = true;
    }

    function search(query) {
        const q = (query || "").trim();
        if (searchProc.running)
            searchProc.running = false;
        if (q.length === 0) {
            root.loading = false;
            root.loadingText = "";
            root.view = "home";
            root.searchResults = [];
            root.lastQuery = "";
            return;
        }
        root.clearMessages();
        root.lastQuery = q;
        root.searchResults = [];
        root.view = "search";
        root.loading = true;
        root.loadingText = `Searching "${q}"...`;
        searchProc.command = [root.helperScript, "search", q];
        searchProc.running = true;
    }

    function openAnime(animeObj) {
        if (!animeObj || !animeObj.id)
            return;
        root.clearMessages();
        root.selectedAnime = {
            id: animeObj.id,
            title: animeObj.title,
            lastEp: animeObj.lastEp || root.findHistoryEp(animeObj.id),
            watchedEps: Array.isArray(animeObj.watchedEps) ? animeObj.watchedEps.map(e => String(e)) : root.findWatchedEps(animeObj.id)
        };
        root.episodes = [];
        root.view = "episodes";
        root.loading = true;
        root.loadingText = `Loading episodes...`;
        if (episodesProc.running)
            episodesProc.running = false;
        episodesProc.command = [root.helperScript, "episodes", animeObj.id];
        episodesProc.running = true;
    }

    function refreshCurrentView() {
        if (root.view === "episodes" && root.selectedAnime) {
            root.openAnime(root.selectedAnime);
        } else if (root.view === "search" && root.lastQuery.length > 0) {
            root.search(root.lastQuery);
        } else {
            root.refreshHistory();
            root.setStatus("Refreshed");
        }
    }

    function goBack() {
        if (root.view === "episodes") {
            root.view = root.searchResults.length > 0 && root.lastQuery.length > 0 ? "search" : "home";
        } else if (root.view === "search") {
            root.view = "home";
        }
    }

    function playEpisode(animeId, title, ep) {
        if (!animeId || !title || !ep)
            return;
        root.busyPlaying = true;
        root.setStatus(`Opening EP ${ep}...`);
        if (playProc.running)
            playProc.running = false;
        playProc.command = [root.helperScript, "play", animeId, title, String(ep), root.mode];
        playProc.running = true;
    }

    function downloadEpisode(animeId, title, ep) {
        if (!animeId || !title || !ep)
            return;
        root.setStatus(`Downloading EP ${ep}...`);
        if (downloadProc.running)
            downloadProc.running = false;
        downloadProc.command = [root.helperScript, "download", animeId, title, String(ep), root.mode];
        downloadProc.running = true;
    }

    function removeHistoryItem(animeId) {
        if (!animeId)
            return;
        if (deleteProc.running)
            deleteProc.running = false;
        deleteProc.command = [root.helperScript, "delete", animeId];
        deleteProc.running = true;
    }

    function clearHistory() {
        if (clearProc.running)
            clearProc.running = false;
        clearProc.command = [root.helperScript, "clear-history"];
        clearProc.running = true;
    }

    function safeParse(raw, fallback) {
        try {
            const parsed = JSON.parse((raw || "").trim());
            return parsed;
        } catch (e) {
            return fallback;
        }
    }

    Process {
        id: historyProc
        stdout: StdioCollector {
            onStreamFinished: {
                const data = root.safeParse(text, []);
                if (Array.isArray(data)) {
                    root.history = data;
                    root.historyUpdated();
                }
            }
        }
    }

    Process {
        id: searchProc
        stdout: StdioCollector {
            onStreamFinished: {
                root.loading = false;
                root.loadingText = "";
                const data = root.safeParse(text, null);
                if (Array.isArray(data)) {
                    root.searchResults = data;
                    root.searchCompleted();
                } else if (data && data.error) {
                    root.searchResults = [];
                    root.setError(data.error);
                } else {
                    root.searchResults = [];
                    root.setError("Search failed");
                }
            }
        }
    }

    Process {
        id: episodesProc
        stdout: StdioCollector {
            onStreamFinished: {
                root.loading = false;
                root.loadingText = "";
                const data = root.safeParse(text, null);
                if (Array.isArray(data)) {
                    root.episodes = data;
                    root.episodesLoaded();
                } else if (data && data.error) {
                    root.episodes = [];
                    root.setError(data.error);
                } else {
                    root.episodes = [];
                    root.setError("Failed to load episodes");
                }
            }
        }
    }

    Process {
        id: playProc
        stdout: StdioCollector {
            onStreamFinished: {
                root.busyPlaying = false;
                const data = root.safeParse(text, null);
                if (data && data.ok) {
                    root.lastPlayed = {
                        id: data.id,
                        title: data.title,
                        ep: data.ep
                    };
                    if (root.selectedAnime && root.selectedAnime.id === data.id) {
                        const prev = Array.isArray(root.selectedAnime.watchedEps) ? root.selectedAnime.watchedEps.slice() : [];
                        const epStr = String(data.ep);
                        if (prev.indexOf(epStr) === -1)
                            prev.push(epStr);
                        root.selectedAnime = {
                            id: root.selectedAnime.id,
                            title: root.selectedAnime.title,
                            lastEp: epStr,
                            watchedEps: prev
                        };
                    }
                    root.setStatus(`Playing EP ${data.ep}`);
                    root.playbackStarted(data.title, data.ep, "best");
                    root.refreshHistory();
                } else {
                    root.setError((data && data.error) ? data.error : "Failed to open mpv");
                }
            }
        }
    }

    Process {
        id: downloadProc
        stdout: StdioCollector {
            onStreamFinished: {
                const data = root.safeParse(text, null);
                if (data && data.ok) {
                    root.setStatus("Saved to ~/Videos/Anime");
                    root.downloadStarted(data.title, data.ep, "best");
                } else {
                    root.setError((data && data.error) ? data.error : "Download failed");
                }
            }
        }
    }

    Process {
        id: deleteProc
        stdout: StdioCollector {
            onStreamFinished: {
                root.refreshHistory();
                root.setStatus("Removed");
            }
        }
    }

    Process {
        id: clearProc
        stdout: StdioCollector {
            onStreamFinished: {
                root.history = [];
                root.historyUpdated();
                root.setStatus("Cleared");
            }
        }
    }

    Component.onCompleted: {
        root.refreshHistory();
    }
}
