pragma Singleton
pragma ComponentBehavior: Bound

import qs.modules.common
import QtQuick
import Quickshell
import Quickshell.Io

/**
 * Simple polled resource usage service with RAM, Swap, and CPU usage.
 */
Singleton {
    id: root
	property real memoryTotal: 1
	property real memoryFree: 0
	property real memoryUsed: memoryTotal - memoryFree
    property real memoryUsedPercentage: memoryUsed / memoryTotal
    property real swapTotal: 1
	property real swapFree: 0
	property real swapUsed: swapTotal - swapFree
    property real swapUsedPercentage: swapTotal > 0 ? (swapUsed / swapTotal) : 0
    property real cpuUsage: 0
    property var previousCpuStats

    // GPU (NVIDIA via nvidia-smi, AMD via sysfs)
    property string gpuName: ""
    property real gpuUsage: 0
    property real gpuMemoryUsed: 0 // MiB
    property real gpuMemoryTotal: 0 // MiB
    property real gpuTemperature: 0 // Celsius
    property bool gpuAvailable: false
    readonly property bool gpuEnabled: Config?.options?.bar?.resources?.alwaysShowGpu ?? false
    readonly property int gpuUpdateInterval: Math.max(5000, Config?.options?.resources?.updateInterval ?? 3000)

    onGpuEnabledChanged: {
        if (!gpuEnabled) gpuAvailable = false
    }

    property string maxAvailableMemoryString: kbToGbString(ResourceUsage.memoryTotal)
    property string maxAvailableSwapString: kbToGbString(ResourceUsage.swapTotal)
    property string maxAvailableCpuString: "--"

    readonly property int historyLength: Config?.options.resources.historyLength ?? 60
    property list<real> cpuUsageHistory: []
    property list<real> memoryUsageHistory: []
    property list<real> swapUsageHistory: []

    function kbToGbString(kb) {
        return (kb / (1024 * 1024)).toFixed(1) + " GB";
    }

    function updateMemoryUsageHistory() {
        memoryUsageHistory = [...memoryUsageHistory, memoryUsedPercentage]
        if (memoryUsageHistory.length > historyLength) {
            memoryUsageHistory.shift()
        }
    }
    function updateSwapUsageHistory() {
        swapUsageHistory = [...swapUsageHistory, swapUsedPercentage]
        if (swapUsageHistory.length > historyLength) {
            swapUsageHistory.shift()
        }
    }
    function updateCpuUsageHistory() {
        cpuUsageHistory = [...cpuUsageHistory, cpuUsage]
        if (cpuUsageHistory.length > historyLength) {
            cpuUsageHistory.shift()
        }
    }
    function updateHistories() {
        updateMemoryUsageHistory()
        updateSwapUsageHistory()
        updateCpuUsageHistory()
    }

	Timer {
		interval: 1
        running: true 
        repeat: true
		onTriggered: {
            // Reload files
            fileMeminfo.reload()
            fileStat.reload()

            // Parse memory and swap usage
            const textMeminfo = fileMeminfo.text()
            memoryTotal = Number(textMeminfo.match(/MemTotal: *(\d+)/)?.[1] ?? 1)
            memoryFree = Number(textMeminfo.match(/MemAvailable: *(\d+)/)?.[1] ?? 0)
            swapTotal = Number(textMeminfo.match(/SwapTotal: *(\d+)/)?.[1] ?? 1)
            swapFree = Number(textMeminfo.match(/SwapFree: *(\d+)/)?.[1] ?? 0)

            // Parse CPU usage
            const textStat = fileStat.text()
            const cpuLine = textStat.match(/^cpu\s+(\d+)\s+(\d+)\s+(\d+)\s+(\d+)\s+(\d+)\s+(\d+)\s+(\d+)/)
            if (cpuLine) {
                const stats = cpuLine.slice(1).map(Number)
                const total = stats.reduce((a, b) => a + b, 0)
                const idle = stats[3]

                if (previousCpuStats) {
                    const totalDiff = total - previousCpuStats.total
                    const idleDiff = idle - previousCpuStats.idle
                    cpuUsage = totalDiff > 0 ? (1 - idleDiff / totalDiff) : 0
                }

                previousCpuStats = { total, idle }
            }

            root.updateHistories()
            interval = Config.options?.resources?.updateInterval ?? 3000
        }
	}

	FileView { id: fileMeminfo; path: "/proc/meminfo" }
    FileView { id: fileStat; path: "/proc/stat" }

    function updateGpuData(output) {
        const line = output.trim()
        if (!line) {
            gpuAvailable = false
            return
        }
        const parts = line.split("|")
        if (parts.length < 5) {
            gpuAvailable = false
            return
        }
        gpuName = parts[0].trim()
        gpuUsage = Math.min(1, Math.max(0, (parseFloat(parts[1]) || 0) / 100))
        gpuMemoryUsed = parseFloat(parts[2]) || 0
        gpuMemoryTotal = parseFloat(parts[3]) || 0
        gpuTemperature = parseFloat(parts[4]) || 0
        gpuAvailable = true
    }

    Timer {
        interval: root.gpuUpdateInterval
        running: root.gpuEnabled
        repeat: true
        triggeredOnStart: true
        onTriggered: gpuProc.running = true
    }

    Process {
        id: gpuProc
        command: ["bash", "-c", [
            "if command -v nvidia-smi >/dev/null 2>&1; then",
            "    nvidia-smi --query-gpu=name,utilization.gpu,memory.used,memory.total,temperature.gpu --format=csv,noheader,nounits 2>/dev/null | head -n1 | sed -E 's/, +/|/g'",
            "    exit 0",
            "fi",
            "for card in /sys/class/drm/card[0-9]*; do",
            "    dev=\"$card/device\"",
            "    [ -r \"$dev/gpu_busy_percent\" ] || continue",
            "    name=$(cat \"$dev/product_name\" 2>/dev/null || basename \"$card\")",
            "    used=$(cat \"$dev/mem_info_vram_used\" 2>/dev/null || echo 0)",
            "    total=$(cat \"$dev/mem_info_vram_total\" 2>/dev/null || echo 0)",
            "    temp=$(cat \"$dev\"/hwmon/hwmon*/temp1_input 2>/dev/null | head -n1)",
            "    tempc=$(awk -v t=\"${temp:-0}\" 'BEGIN { printf \"%.0f\", t / 1000 }')",
            "    usedmb=$(awk -v b=\"$used\" 'BEGIN { printf \"%.0f\", b / 1048576 }')",
            "    totalmb=$(awk -v b=\"$total\" 'BEGIN { printf \"%.0f\", b / 1048576 }')",
            "    printf '%s|%s|%s|%s|%s\\n' \"$name\" \"$(cat \"$dev/gpu_busy_percent\")\" \"$usedmb\" \"$totalmb\" \"$tempc\"",
            "    exit 0",
            "done",
            "exit 0"
        ].join("\n")]
        stdout: StdioCollector {
            onStreamFinished: root.updateGpuData(text)
        }
    }

    Process {
        id: findCpuMaxFreqProc
        environment: ({
            LANG: "C",
            LC_ALL: "C"
        })
        command: ["bash", "-c", "lscpu | grep 'CPU max MHz' | awk '{print $4}'"]
        running: true
        stdout: StdioCollector {
            id: outputCollector
            onStreamFinished: {
                root.maxAvailableCpuString = (parseFloat(outputCollector.text) / 1000).toFixed(0) + " GHz"
            }
        }
    }
}
