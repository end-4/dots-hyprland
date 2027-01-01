pragma ComponentBehavior: Bound
pragma Singleton
import qs.modules.common
import qs.modules.common.utils
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.services
import QtQuick
import QtQuick.Controls
import Qt.labs.synchronizer
import Quickshell

Singleton {
    id: root

    enum Action {
        Copy,
        Edit,
        Search,
        CharRecognition,
        Record,
        RecordWithSound
    }

    property string imageSearchEngineBaseUrl: Config.options.search.imageSearch.imageSearchEngineBaseUrl
    property string fileUploadApiEndpoint: "https://uguu.se/upload" // dead (NXDOMAIN); only non-Lens engines still use it
    readonly property string lensSearchScriptPath: FileUtils.trimFileProtocol(`${Directories.scriptPath}/images/lens-search.sh`)

    function getCommand(x, y, width, height, screenshotPath, action, saveDir = "") {
        // Set command for action
        const rx = Math.round(x);
        const ry = Math.round(y);
        const rw = Math.round(width);
        const rh = Math.round(height);
        const cropBase = `magick ${StringUtils.shellSingleQuoteEscape(screenshotPath)} `
            + `-crop ${rw}x${rh}+${rx}+${ry} +repage`
        const cropToStdout = `${cropBase} -`
        const cropInPlace = `${cropBase} '${StringUtils.shellSingleQuoteEscape(screenshotPath)}'`
        const cleanup = `rm '${StringUtils.shellSingleQuoteEscape(screenshotPath)}'`
        const slurpRegion = `${rx},${ry} ${rw}x${rh}`
        const uploadAndGetUrl = (filePath) => {
            return `curl -sF files[]=@'${StringUtils.shellSingleQuoteEscape(filePath)}' ${root.fileUploadApiEndpoint} | jq -r '.files[0].url'`
        }
        const annotationCommand = `${Config.options.regionSelector.annotation.useSatty ? "satty" : "swappy"} -f -`;
        switch (action) {
            case ScreenshotAction.Action.Copy:
                if (saveDir === "") {
                    // not saving the screenshot, just copy to clipboard
                    return ["bash", "-c", `${cropToStdout} | wl-copy && ${cleanup}`]
                    break;
                }
                return [
                    "bash", "-c",
                    `mkdir -p '${StringUtils.shellSingleQuoteEscape(saveDir)}' && \
                    saveFileName="screenshot-$(date '+%Y-%m-%d_%H.%M.%S').png" && \
                    savePath="${saveDir}/$saveFileName" && \
                    ${cropToStdout} | tee >(wl-copy) > "$savePath" && \
                    ${cleanup}`
                ]

                break;
            case ScreenshotAction.Action.Edit:
                return ["bash", "-c", `${cropToStdout} | ${annotationCommand} && ${cleanup}`]
                break;
            case ScreenshotAction.Action.Search:
                if (root.imageSearchEngineBaseUrl.includes("lens.google.com")) {
                    // uguu.se, the upload host for uploadbyurl, is gone (NXDOMAIN, 2026-12), so
                    // Lens opened with no image. lens-search.sh has the browser post the crop to
                    // Lens itself (a curl upload opens without the picture); no third-party host
                    // sees the image. The crop is passed by path and deleted right after.
                    const lensScript = StringUtils.shellSingleQuoteEscape(root.lensSearchScriptPath)
                    return ["bash", "-c", `${cropInPlace} && bash '${lensScript}' '${StringUtils.shellSingleQuoteEscape(screenshotPath)}' `
                        + `|| notify-send -a 'Google Lens' 'Image search failed' 'Could not prepare the screenshot for Google Lens'; `
                        + `${cleanup}`]
                }
                return ["bash", "-c", `${cropInPlace} && xdg-open "${root.imageSearchEngineBaseUrl}$(${uploadAndGetUrl(screenshotPath)})" && ${cleanup}`]
                break;
            case ScreenshotAction.Action.CharRecognition: {
                const escapedPath = StringUtils.shellSingleQuoteEscape(screenshotPath);
                return ["bash", "-c",
                    `trap "rm -f '${escapedPath}'" EXIT; ` +
                    `${cropInPlace} || { notify-send -a 'OCR' -i document_scanner 'OCR' 'Failed to capture the selected region'; exit 1; }; ` +
                    `langs="$(tesseract --list-langs 2>/dev/null | awk 'NR>1{print $1}' | paste -sd+ -)"; ` +
                    `text="$(tesseract '${escapedPath}' stdout \${langs:+-l "$langs"} 2>/dev/null)" || { notify-send -a 'OCR' -i document_scanner 'OCR' 'Failed to extract text from the selected region'; exit 1; }; ` +
                    `if [ -z "$(printf '%s' "$text" | tr -d '[:space:]')" ]; then notify-send -a 'OCR' -i document_scanner 'OCR' 'No text found in the selected region'; ` +
                    `else printf '%s' "$text" | wl-copy; fi`
                ]
                break;
            }
            case ScreenshotAction.Action.Record:
                return ["bash", "-c", `${Directories.recordScriptPath} --region '${slurpRegion}'`]
                break;
            case ScreenshotAction.Action.RecordWithSound:
                return ["bash", "-c", `${Directories.recordScriptPath} --region '${slurpRegion}' --sound`]
                break;
            default:
                console.warn("[Region Selector] Unknown snip action, skipping snip.");
                return;
        }
    }
}
