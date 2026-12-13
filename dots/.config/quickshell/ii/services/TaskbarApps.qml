pragma Singleton

import qs.modules.common
import QtQuick
import Quickshell
import Quickshell.Wayland

Singleton {
    id: root

    function isPinned(appId) {
        return Config.options.dock.pinnedApps.indexOf(appId) !== -1;
    }

    function togglePin(appId) {
        if (root.isPinned(appId)) {
            Config.options.dock.pinnedApps = Config.options.dock.pinnedApps.filter(id => id !== appId)
        } else {
            Config.options.dock.pinnedApps = Config.options.dock.pinnedApps.concat([appId])
        }
    }

    property list<var> apps: []
    property var _entriesByAppId: ({})

    readonly property var rawAppEntries: {
        var map = new Map();

        // Pinned apps
        const pinnedApps = Config.options?.dock.pinnedApps ?? [];
        for (const appId of pinnedApps) {
            if (!map.has(appId.toLowerCase())) map.set(appId.toLowerCase(), ({
                pinned: true,
                toplevels: []
            }));
        }

        // Separator
        if (pinnedApps.length > 0) {
            map.set("SEPARATOR", { pinned: false, toplevels: [] });
        }

        // Ignored apps
        const ignoredRegexStrings = Config.options?.dock.ignoredAppRegexes ?? [];
        const ignoredRegexes = ignoredRegexStrings.map(pattern => new RegExp(pattern, "i"));
        // Open windows
        for (const toplevel of ToplevelManager.toplevels.values) {
            if (ignoredRegexes.some(re => re.test(toplevel.appId))) continue;
            const key = toplevel.appId.toLowerCase();
            if (!map.has(key)) map.set(key, ({
                pinned: false,
                toplevels: []
            }));
            map.get(key).toplevels.push(toplevel);
        }

        const raw = [];
        for (const [key, value] of map) {
            raw.push({ appId: key, toplevels: value.toplevels, pinned: value.pinned });
        }
        return raw;
    }

    function _syncApps() {
        const raw = root.rawAppEntries;
        const nextCache = {};
        const nextApps = [];

        for (let i = 0; i < raw.length; ++i) {
            const item = raw[i];
            let entry = root._entriesByAppId[item.appId];
            if (entry) {
                entry.toplevels = item.toplevels;
                entry.pinned = item.pinned;
            } else {
                entry = appEntryComp.createObject(root, {
                    appId: item.appId,
                    toplevels: item.toplevels,
                    pinned: item.pinned
                });
            }
            nextCache[item.appId] = entry;
            nextApps.push(entry);
        }

        const oldCache = root._entriesByAppId;
        root._entriesByAppId = nextCache;
        root.apps = nextApps;

        for (const key in oldCache) {
            if (!nextCache[key] && oldCache[key]) {
                oldCache[key].destroy();
            }
        }
    }

    onRawAppEntriesChanged: _syncApps()
    Component.onCompleted: _syncApps()

    component TaskbarAppEntry: QtObject {
        id: wrapper
        required property string appId
        required property list<var> toplevels
        required property bool pinned
    }
    Component {
        id: appEntryComp
        TaskbarAppEntry {}
    }
}
