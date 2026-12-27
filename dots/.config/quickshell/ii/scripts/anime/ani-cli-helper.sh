#!/usr/bin/env bash
set -euo pipefail

# Read API configuration from the installed ani-cli when available so endpoints stay in sync.
ANI_CLI_BIN="$(command -v ani-cli || true)"
base_api="https://hianime.at"
search_api="${base_api}/search?keyword=%s"
episodes_api="${base_api}/api/theme/episode/list/%s"
servers_api="${base_api}/api/theme/episode/servers?episodeId=%s"
agent="Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36"

if [[ -n "$ANI_CLI_BIN" && -r "$ANI_CLI_BIN" ]]; then
    val="$(sed -nE 's|^base_api="([^"]+)"$|\1|p' "$ANI_CLI_BIN" | head -n 1 || true)"
    [[ -n "$val" ]] && base_api="$val"
    search_api="${base_api}/search?keyword=%s"
    episodes_api="${base_api}/api/theme/episode/list/%s"
    servers_api="${base_api}/api/theme/episode/servers?episodeId=%s"
    val="$(sed -nE 's|^agent="([^"]+)"$|\1|p' "$ANI_CLI_BIN" | head -n 1 || true)"
    [[ -n "$val" ]] && agent="$val"
fi

# Pick best available curl binary (matches ani-cli order)
curl_exe=""
for c in curl_firefox135 curl_chrome136 curl_chrome116 curl_ff117 curl; do
    if command -v "$c" >/dev/null 2>&1; then
        curl_exe="$c"
        break
    fi
done
[[ -z "$curl_exe" ]] && { jq -n '{ok:false,error:"curl not found"}'; exit 1; }

hist_dir="${ANI_CLI_HIST_DIR:-${XDG_STATE_HOME:-$HOME/.local/state}/ani-cli}"
histfile="${hist_dir}/ani-hsts"
watchedfile="${hist_dir}/watched.json"
mkdir -p "$hist_dir"
[[ ! -f "$histfile" ]] && : >"$histfile"
[[ ! -f "$watchedfile" ]] && echo '{}' >"$watchedfile"

download_dir="${ANI_CLI_DOWNLOAD_DIR:-$HOME/Videos/Anime}"

hianime_curl() {
    local url="$1"
    shift
    local response http_code
    response="$("$curl_exe" -sL -A "$agent" --max-time 15 -w ' %{http_code}' "$@" "$url")" || return 1
    http_code="${response##* }"
    response="${response% *}"
    case "$http_code" in
        2??) printf "%s" "$response" ;;
        *)
            if printf "%s" "$response" | grep -qi "Just a moment"; then
                return 2
            fi
            return 1
            ;;
    esac
}

b64_decode() {
    printf "%s\n" "$1" | base64 -d 2>/dev/null || printf "%s\n" "$1" | openssl base64 -d -A 2>/dev/null
}

deobfuscate_blob() (
    local bytes
    bytes="$(b64_decode "$1" | od -v -An -tu1)"
    set -- 111 116 97 107 117 45 101 109 98 101 100 45 118 49
    local output="" byte ch
    for byte in $bytes; do
        ch=$((byte ^ $1))
        output="${output}\\0$((ch / 64))$(((ch / 8) % 8))$((ch % 8))"
        set -- "$@" "$1"
        shift
    done
    printf "%b" "$output"
)

urlencode() {
    printf "%s" "$1" | sed 's| |+|g'
}

html_unescape() {
    sed -e "s|&#039;|'|g" -e 's|&quot;|"|g' -e "s|&amp;|\&|g" -e "s|&#x27;|'|g"
}

fetch_episodes_raw() {
    local anime_id="$1"
    local num_id="${anime_id##*-}"
    local url page
    # shellcheck disable=SC2059
    url="$(printf "$episodes_api" "$num_id")"
    page="$(hianime_curl "$url")" || return $?
    printf "%s" "$page" | sed 's|\\||g; s|ep-item|\nep-item|g' |
        sed -nE "s|.*data-number=\"([^\"]*)\".*data-id=\"([0-9]+)\".*/watch/${anime_id}[?]ep=.*|\\2\\t\\1|p"
}

update_history() {
    local ep_no="$1" anime_id="$2" anime_title="$3"
    local tmp="${histfile}.new"
    local existing_cover=""
    existing_cover="$(awk -F'\t' -v id="$anime_id" '$2 == id && NF >= 4 { print $4; exit }' "$histfile" 2>/dev/null || true)"
    awk -F'\t' -v id="$anime_id" '$2 != id' "$histfile" >"$tmp"
    if [[ -n "$existing_cover" ]]; then
        printf "%s\t%s\t%s\t%s\n" "$ep_no" "$anime_id" "$anime_title" "$existing_cover" >>"$tmp"
    else
        printf "%s\t%s\t%s\n" "$ep_no" "$anime_id" "$anime_title" >>"$tmp"
    fi
    mv "$tmp" "$histfile"

    local wtmp="${watchedfile}.new"
    jq --arg id "$anime_id" --arg ep "$ep_no" '
        .[$id] = (((.[$id] // []) + [$ep]) | unique)
    ' "$watchedfile" >"$wtmp" 2>/dev/null && mv "$wtmp" "$watchedfile" || rm -f "$wtmp"
}

resolve_stream() {
    local anime_id="$1" ep_no="$2" mode="$3" quality="$4"
    local ep_maps ep_id servers_url servers hash embed blob json m3u8_master links selected
    ep_maps="$(fetch_episodes_raw "$anime_id")" || return 1
    ep_id="$(printf "%s\n" "$ep_maps" | sed -nE "s|^([0-9]+)\t${ep_no}$|\1|p" | head -n 1)"
    [[ -z "$ep_id" ]] && { echo "Episode ${ep_no} not found" >&2; return 1; }

    # shellcheck disable=SC2059
    servers_url="$(printf "$servers_api" "$ep_id")"
    servers="$(hianime_curl "$servers_url" | sed 's|\\"|"|g; s|server-item|\nserver-item|g')" || return 1
    hash="$(printf "%s\n" "$servers" | sed -nE 's|.*data-type="'"$mode"'".*data-server-name="ZokoAnime".*data-hash="([^"]*)".*|\1|p' | head -n 1)"
    [[ -z "$hash" ]] && { echo "No ZokoAnime source found for ${mode}" >&2; return 1; }

    embed="$(b64_decode "$hash")"
    [[ -z "$embed" ]] && { echo "Failed to decode stream embed" >&2; return 1; }

    STREAM_REFR="$(printf "%s" "$embed" | sed -E 's|^(https?://[^/]*).*|\1/|')"
    blob="$(hianime_curl "$embed" | sed -nE 's|.*window\.__P="([^"]*)".*|\1|p')" || return 1
    [[ -z "$blob" ]] && { echo "Failed to fetch embed payload" >&2; return 1; }

    json="$(deobfuscate_blob "$blob")"
    m3u8_master="$(printf "%s" "$json" | sed -nE 's|.*"src":"([^"]*\.m3u8[^"]*)".*|\1|p')"
    [[ -z "$m3u8_master" ]] && { echo "No m3u8 master playlist found" >&2; return 1; }

    STREAM_SUB="$(printf "%s" "$json" | sed 's|.*"subtitles":\[||; s|\].*||; s|},{|}\n{|g' | grep -m 1 '"default":true' | sed -nE 's|.*"src":"([^"]*)".*|\1|p' || true)"

    links="$(hianime_curl "$m3u8_master" -e "$STREAM_REFR" |
        sed 's|^#EXT-X-STREAM.*x||g; s|,.*|p|g; /^#/d; $!N; s|\n| >|;/EXT-X-I-FRAME/d' |
        sed "\|>https*://|!s|>|>${m3u8_master%/*}/|" | sort -g -r -s)"
    [[ -z "$links" ]] && { echo "No stream qualities found" >&2; return 1; }

    selected="$(printf "%s\n" "$links" | head -n 1)"
    STREAM_URL="$(printf "%s" "$selected" | cut -d '>' -f 2)"
    [[ -z "$STREAM_URL" ]] && { echo "Failed to parse stream URL" >&2; return 1; }
    return 0
}

cmd="${1:-}"
shift || true

case "$cmd" in
    history)
        if [[ ! -s "$histfile" ]]; then
            echo '[]'
            exit 0
        fi
        jq -R -s --slurpfile watched "$watchedfile" '
            ($watched[0] // {}) as $w
            | split("\n")
            | map(select(length > 0))
            | map(split("\t"))
            | map(select(length >= 3))
            | map({
                lastEp: .[0],
                id: .[1],
                title: .[2],
                cover: (.[3] // ""),
                watchedEps: ($w[.[1]] // [.[0]])
            })
            | reverse
        ' "$histfile"
        ;;

    search)
        query="${*:-}"
        [[ -z "$query" ]] && { echo '[]'; exit 0; }
        encoded="$(urlencode "$query")"
        # shellcheck disable=SC2059
        url="$(printf "$search_api" "$encoded")"
        page="$(hianime_curl "$url")" || {
            rc=$?
            if [[ "$rc" -eq 2 ]]; then
                jq -n '{ok:false,error:"Blocked by Cloudflare"}'
            else
                jq -n '{ok:false,error:"Search request failed"}'
            fi
            exit 1
        }
        printf "%s" "$page" |
            sed '/id="main-sidebar"/,$d' |
            tr '\n' ' ' |
            sed 's|<div class="film-detail">|\n<div class="film-detail">|g' |
            sed -nE 's|.*<h3 class="film-name">[[:space:]]*<a href="[^"]*/([^"/]*)"[[:space:]]*title="([^"]*)".*|\1\t\2|p' |
            html_unescape |
            jq -R -s '
                split("\n")
                | map(select(length > 0))
                | map(split("\t"))
                | map(select(length >= 2))
                | map({id: .[0], title: (.[1:] | join("\t"))})
            '
        ;;

    episodes)
        anime_id="${1:-}"
        [[ -z "$anime_id" ]] && { jq -n '{ok:false,error:"Missing anime id"}'; exit 1; }
        raw="$(fetch_episodes_raw "$anime_id")" || {
            rc=$?
            if [[ "$rc" -eq 2 ]]; then
                jq -n '{ok:false,error:"Blocked by Cloudflare"}'
            else
                jq -n '{ok:false,error:"Failed to load episodes"}'
            fi
            exit 1
        }
        printf "%s\n" "$raw" | jq -R -s '
            split("\n")
            | map(select(length > 0))
            | map(split("\t"))
            | map(select(length >= 2))
            | map({epId: .[0], ep: .[1]})
        '
        ;;

    play)
        anime_id="${1:-}"
        anime_title="${2:-}"
        ep_no="${3:-1}"
        mode="${4:-sub}"
        quality="${5:-best}"
        [[ -z "$anime_id" || -z "$anime_title" ]] && { jq -n '{ok:false,error:"Missing anime id or title"}'; exit 1; }

        STREAM_REFR=""
        STREAM_SUB=""
        STREAM_URL=""
        err_file="$(mktemp)"
        if ! resolve_stream "$anime_id" "$ep_no" "$mode" "$quality" 2>"$err_file"; then
            err="$(cat "$err_file" 2>/dev/null || true)"
            rm -f "$err_file"
            jq -n --arg error "${err:-Failed to resolve stream}" '{ok:false,error:$error}'
            exit 1
        fi
        rm -f "$err_file"

        if ! command -v mpv >/dev/null 2>&1; then
            jq -n '{ok:false,error:"mpv is not installed"}'
            exit 1
        fi

        update_history "$ep_no" "$anime_id" "$anime_title"
        command -v logger >/dev/null 2>&1 && logger -t ani-cli "${anime_title} ${ep_no}" || true

        mpv_args=("--referrer=${STREAM_REFR}" "--force-media-title=${anime_title} Episode ${ep_no}")
        [[ -n "$STREAM_SUB" ]] && mpv_args+=("--sub-file=${STREAM_SUB}")
        if command -v setsid >/dev/null 2>&1; then
            setsid -f mpv "${mpv_args[@]}" "$STREAM_URL" </dev/null >/dev/null 2>&1
        else
            nohup mpv "${mpv_args[@]}" "$STREAM_URL" </dev/null >/dev/null 2>&1 &
        fi

        jq -n --arg id "$anime_id" --arg title "$anime_title" --arg ep "$ep_no" --arg mode "$mode" \
            '{ok:true,id:$id,title:$title,ep:$ep,mode:$mode}'
        ;;

    download)
        anime_id="${1:-}"
        anime_title="${2:-}"
        ep_no="${3:-1}"
        mode="${4:-sub}"
        quality="${5:-best}"
        [[ -z "$anime_id" || -z "$anime_title" ]] && { jq -n '{ok:false,error:"Missing anime id or title"}'; exit 1; }

        STREAM_REFR=""
        STREAM_SUB=""
        STREAM_URL=""
        err_file="$(mktemp)"
        if ! resolve_stream "$anime_id" "$ep_no" "$mode" "$quality" 2>"$err_file"; then
            err="$(cat "$err_file" 2>/dev/null || true)"
            rm -f "$err_file"
            jq -n --arg error "${err:-Failed to resolve stream}" '{ok:false,error:$error}'
            exit 1
        fi
        rm -f "$err_file"

        mkdir -p "$download_dir"
        safe_name="$(printf "%s Episode %s" "$anime_title" "$ep_no" | tr '/:' '-')"
        out_mp4="${download_dir}/${safe_name}.mp4"
        out_vtt="${download_dir}/${safe_name}.vtt"

        if [[ -n "$STREAM_SUB" ]]; then
            "$curl_exe" -sL -A "$agent" -e "$STREAM_REFR" --max-time 15 "$STREAM_SUB" -o "$out_vtt" || true
        fi

        if command -v yt-dlp >/dev/null 2>&1; then
            if command -v setsid >/dev/null 2>&1; then
                setsid -f yt-dlp --referer "$STREAM_REFR" "$STREAM_URL" --no-skip-unavailable-fragments --fragment-retries infinite -N 16 -o "$out_mp4" </dev/null >/dev/null 2>&1
            else
                nohup yt-dlp --referer "$STREAM_REFR" "$STREAM_URL" --no-skip-unavailable-fragments --fragment-retries infinite -N 16 -o "$out_mp4" </dev/null >/dev/null 2>&1 &
            fi
        elif command -v ffmpeg >/dev/null 2>&1; then
            if command -v setsid >/dev/null 2>&1; then
                setsid -f ffmpeg -y -extension_picky 0 -referer "$STREAM_REFR" -loglevel error -i "$STREAM_URL" -c copy "$out_mp4" </dev/null >/dev/null 2>&1
            else
                nohup ffmpeg -y -extension_picky 0 -referer "$STREAM_REFR" -loglevel error -i "$STREAM_URL" -c copy "$out_mp4" </dev/null >/dev/null 2>&1 &
            fi
        else
            jq -n '{ok:false,error:"Neither yt-dlp nor ffmpeg is installed"}'
            exit 1
        fi

        jq -n --arg path "$out_mp4" --arg title "$anime_title" --arg ep "$ep_no" \
            '{ok:true,path:$path,title:$title,ep:$ep}'
        ;;

    delete)
        anime_id="${1:-}"
        [[ -z "$anime_id" ]] && { jq -n '{ok:false,error:"Missing anime id"}'; exit 1; }
        tmp="${histfile}.new"
        awk -F'\t' -v id="$anime_id" '$2 != id' "$histfile" >"$tmp"
        mv "$tmp" "$histfile"
        wtmp="${watchedfile}.new"
        jq --arg id "$anime_id" 'del(.[$id])' "$watchedfile" >"$wtmp" 2>/dev/null && mv "$wtmp" "$watchedfile" || rm -f "$wtmp"
        jq -n --arg id "$anime_id" '{ok:true,id:$id}'
        ;;

    clear-history)
        : >"$histfile"
        echo '{}' >"$watchedfile"
        echo '{"ok":true}'
        ;;

    *)
        jq -n --arg cmd "$cmd" '{ok:false,error:("Unknown command: " + $cmd)}'
        exit 1
        ;;
esac
