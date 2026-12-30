#!/usr/bin/env bash
# archive.sh — 通过 XcodeGen + xcodebuild 归档、Developer ID 公证、同步 Xcode Organizer 状态并导出 App
#
# 用法：
#   bash archive.sh                                  # 归档 -> 上传公证 -> 等待完成 -> 同步 Organizer -> 导出到 ~/Downloads
#   bash archive.sh --archive-only                   # 仅生成 .xcarchive（位于 Xcode Organizer 归档目录）
#   bash archive.sh --export-dir ~/Downloads         # 指定导出目录（默认 ~/Downloads）
#   bash archive.sh --no-export                      # 公证并同步 Organizer 状态，不复制导出 .app
#   bash archive.sh --sync-organizer <xcarchive>     # 仅将已公证 .xcarchive 的 Organizer 状态同步为 Ready to distribute
#   bash archive.sh --export-existing <xcarchive>    # 对已有已上传归档等待/导出公证后的 .app 并同步 Organizer 状态
#   bash archive.sh --team-id <TEAM_ID> --sign-identity "<IDENTITY>"
#
# 说明：
#   - 归档产物默认写入 ~/Library/Developer/Xcode/Archives/YYYY-MM-DD/，可直接在 Xcode Organizer 查看。
#   - `xcodebuild -exportNotarizedApp` 会完成 ticket stapling 并写入 Submissions/<id>/notarization-log.json，
#     但不会更新 .xcarchive/Info.plist 中 Organizer 使用的 Distributions 事件字段；
#     本脚本在确认 notarization-log.json 为 Accepted 且 stapler validate 通过后，按 Organizer 规范回写
#     processingCompletedEvent，使 Xcode Organizer 正确显示 "Ready to distribute"。

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/scripts/app_bundle_metadata.sh"
load_app_metadata "$SCRIPT_DIR"
load_xcode_project_metadata "$SCRIPT_DIR"

ARCHIVE_ONLY=false
NO_EXPORT=false
EXPORT_DIR="$HOME/Downloads"
ARCHIVE_PATH=""
SYNC_ONLY_ARCHIVE=""
EXPORT_EXISTING_ARCHIVE=""
TEAM_ID="${DEVELOPMENT_TEAM:-}"
SIGN_IDENTITY="${CODE_SIGN_IDENTITY:-}"
POLL_INTERVAL=30
TIMEOUT_SECONDS=1200

usage() {
    sed -n '2,18p' "$0" | sed 's/^# \{0,1\}//'
}

while [[ $# -gt 0 ]]; do
    case "$1" in
    --archive-only)
        ARCHIVE_ONLY=true
        shift
        ;;
    --no-export)
        NO_EXPORT=true
        shift
        ;;
    --export-dir)
        [[ $# -ge 2 ]] || { echo "错误: --export-dir 需要目录路径" >&2; exit 1; }
        EXPORT_DIR="$2"
        shift 2
        ;;
    --archive-path)
        [[ $# -ge 2 ]] || { echo "错误: --archive-path 需要 .xcarchive 路径" >&2; exit 1; }
        ARCHIVE_PATH="$2"
        shift 2
        ;;
    --sync-organizer)
        [[ $# -ge 2 ]] || { echo "错误: --sync-organizer 需要 .xcarchive 路径" >&2; exit 1; }
        SYNC_ONLY_ARCHIVE="$2"
        shift 2
        ;;
    --export-existing)
        [[ $# -ge 2 ]] || { echo "错误: --export-existing 需要 .xcarchive 路径" >&2; exit 1; }
        EXPORT_EXISTING_ARCHIVE="$2"
        shift 2
        ;;
    --team-id)
        [[ $# -ge 2 ]] || { echo "错误: --team-id 需要 Team ID" >&2; exit 1; }
        TEAM_ID="$2"
        shift 2
        ;;
    --sign-identity)
        [[ $# -ge 2 ]] || { echo "错误: --sign-identity 需要签名证书名称" >&2; exit 1; }
        SIGN_IDENTITY="$2"
        shift 2
        ;;
    --poll-interval)
        [[ $# -ge 2 ]] || { echo "错误: --poll-interval 需要秒数" >&2; exit 1; }
        POLL_INTERVAL="$2"
        shift 2
        ;;
    --timeout)
        [[ $# -ge 2 ]] || { echo "错误: --timeout 需要秒数" >&2; exit 1; }
        TIMEOUT_SECONDS="$2"
        shift 2
        ;;
    -h | --help)
        usage
        exit 0
        ;;
    *)
        echo "错误: 未知参数 $1" >&2
        usage >&2
        exit 1
        ;;
    esac
done

TEMP_DIRS=()
cleanup() {
    for d in "${TEMP_DIRS[@]:-}"; do
        [[ -n "$d" && -d "$d" ]] && rm -rf "$d"
    done
}
trap cleanup EXIT

make_temp_dir() {
    local d
    d="$(mktemp -d "${TMPDIR:-/tmp}/ysvp-archive.XXXXXX")"
    TEMP_DIRS+=("$d")
    echo "$d"
}

resolve_signing_config() {
    local identities=()
    while IFS= read -r line; do
        [[ -n "$line" ]] && identities+=("$line")
    done < <(
        security find-identity -v -p codesigning 2>/dev/null |
            sed -n 's/.*"\(Developer ID Application: [^"]*\)".*/\1/p'
    )

    if [[ -z "$SIGN_IDENTITY" ]]; then
        local matches=()
        local id
        for id in "${identities[@]:-}"; do
            if [[ -z "$TEAM_ID" || "$id" == *"($TEAM_ID)"* ]]; then
                matches+=("$id")
            fi
        done

        if [[ "${#matches[@]}" -eq 0 ]]; then
            echo "错误: 钥匙串中未找到可用的 Developer ID Application 证书。" >&2
            echo "请确认已安装证书，或通过 --sign-identity / --team-id 显式指定。" >&2
            exit 1
        elif [[ "${#matches[@]}" -gt 1 ]]; then
            echo "错误: 检测到多个 Developer ID Application 证书，请通过 --team-id 或 --sign-identity 指定：" >&2
            printf '  - %s\n' "${matches[@]}" >&2
            exit 1
        fi
        SIGN_IDENTITY="${matches[0]}"
    fi

    if [[ -z "$TEAM_ID" ]]; then
        if [[ "$SIGN_IDENTITY" =~ \(([A-Z0-9]{10})\)$ ]]; then
            TEAM_ID="${BASH_REMATCH[1]}"
        else
            echo "错误: 无法从证书名称 '$SIGN_IDENTITY' 解析 Team ID，请通过 --team-id 显式指定。" >&2
            exit 1
        fi
    fi
}

default_archive_path() {
    local date_dir stamp base candidate suffix
    date_dir="$(date +%Y-%m-%d)"
    stamp="$(date '+%Y-%m-%d, %H.%M')"
    base="$HOME/Library/Developer/Xcode/Archives/$date_dir/$SCHEME $stamp"
    candidate="$base.xcarchive"
    suffix=2
    while [[ -e "$candidate" ]]; do
        candidate="$base ($suffix).xcarchive"
        suffix=$((suffix + 1))
    done
    echo "$candidate"
}

sync_organizer_status() {
    local archive_path="$1"

    python3 - "$archive_path" <<'PY'
import datetime
import json
import os
import plistlib
import subprocess
import sys
import tempfile

archive_path = sys.argv[1]
info_plist_path = os.path.join(archive_path, "Info.plist")
if not os.path.isfile(info_plist_path):
    print(f"错误: 找不到归档 Info.plist: {info_plist_path}", file=sys.stderr)
    sys.exit(1)

with open(info_plist_path, "rb") as f:
    info = plistlib.load(f)

distributions = info.get("Distributions")
if not isinstance(distributions, list) or not distributions:
    print("错误: 归档 Info.plist 中没有 Distributions 记录，无法同步 Organizer 状态。", file=sys.stderr)
    sys.exit(1)

app_rel_path = info.get("ApplicationProperties", {}).get("ApplicationPath", "")
app_basename = os.path.basename(app_rel_path) if app_rel_path else ""

updated_any = False
latest_accepted = False
latest_dist = distributions[-1] if isinstance(distributions[-1], dict) else None
latest_id = latest_dist.get("identifier") if latest_dist else None

for dist in distributions:
    if not isinstance(dist, dict):
        continue
    identifier = dist.get("identifier")
    if not identifier:
        continue

    submission_dir = os.path.join(archive_path, "Submissions", identifier)
    log_path = os.path.join(submission_dir, "notarization-log.json")
    if not os.path.isfile(log_path):
        continue

    with open(log_path, "r", encoding="utf-8") as f:
        log_data = json.load(f)

    status = log_data.get("status")
    status_code = log_data.get("statusCode")
    mtime = os.path.getmtime(log_path)
    completed_iso = datetime.datetime.fromtimestamp(
        mtime, tz=datetime.timezone.utc
    ).strftime("%Y-%m-%dT%H:%M:%SZ")

    if status == "Accepted" and status_code == 0:
        if app_basename:
            submission_app = os.path.join(submission_dir, app_basename)
            if os.path.isdir(submission_app):
                res = subprocess.run(
                    ["xcrun", "stapler", "validate", submission_app],
                    capture_output=True,
                    text=True,
                )
                if res.returncode != 0:
                    print(
                        f"错误: {submission_app} 尚未通过 stapler validate，拒绝写入 Ready to distribute:\n"
                        f"{res.stdout}\n{res.stderr}",
                        file=sys.stderr,
                    )
                    sys.exit(1)

        completed_event = {
            "date": completed_iso,
            "errors": [],
            "infoMessages": [],
            "shortTitle": "Ready",
            "state": "success",
            "title": "Ready to distribute",
            "warnings": [],
        }
        if dist.get("processingCompletedEvent") != completed_event or "processingEvent" in dist:
            dist.pop("processingEvent", None)
            dist["processingCompletedEvent"] = completed_event
            updated_any = True
        if identifier == latest_id:
            latest_accepted = True
        print(f">>> 已确认公证通过 ({identifier})，Organizer 状态同步为 Ready to distribute")
    elif status in ("Invalid", "Rejected") and identifier == latest_id:
        issues = log_data.get("issues") or []
        print(f"错误: 最新一次 Apple 公证未通过 ({identifier}, status={status}):", file=sys.stderr)
        print(json.dumps(issues, ensure_ascii=False, indent=2), file=sys.stderr)
        sys.exit(1)

if not latest_accepted:
    print("错误: 最新一次上传记录尚未生成 Accepted 的 notarization-log.json。", file=sys.stderr)
    sys.exit(1)

if updated_any:
    fd, tmp_path = tempfile.mkstemp(dir=archive_path, prefix=".Info.plist.", suffix=".tmp")
    try:
        with os.fdopen(fd, "wb") as tmp_file:
            plistlib.dump(info, tmp_file, fmt=plistlib.FMT_XML, sort_keys=True)
        os.replace(tmp_path, info_plist_path)
    except Exception:
        if os.path.exists(tmp_path):
            os.unlink(tmp_path)
        raise
    print(f">>> 已更新 Xcode Organizer 归档清单: {info_plist_path}")
else:
    print(f">>> Xcode Organizer 归档清单已是最新状态: {info_plist_path}")
PY
}

check_submission_rejection() {
    local archive_path="$1"
    python3 - "$archive_path" <<'PY'
import json
import os
import plistlib
import sys

archive_path = sys.argv[1]
info_path = os.path.join(archive_path, "Info.plist")
if not os.path.isfile(info_path):
    sys.exit(0)

with open(info_path, "rb") as f:
    info = plistlib.load(f)

distributions = info.get("Distributions") or []
if not distributions or not isinstance(distributions[-1], dict):
    sys.exit(0)

identifier = distributions[-1].get("identifier")
if not identifier:
    sys.exit(0)

log_path = os.path.join(archive_path, "Submissions", identifier, "notarization-log.json")
if not os.path.isfile(log_path):
    sys.exit(0)

with open(log_path, "r", encoding="utf-8") as f:
    data = json.load(f)

if data.get("status") in ("Invalid", "Rejected"):
    print(f"错误: Apple 公证被拒绝 ({log_path}):", file=sys.stderr)
    print(json.dumps(data.get("issues") or data, ensure_ascii=False, indent=2), file=sys.stderr)
    sys.exit(2)
PY
}

archive_app_basename() {
    local archive_path="$1"
    local app_rel_path
    app_rel_path="$(read_info_plist_value "$archive_path/Info.plist" "ApplicationProperties:ApplicationPath")"
    basename "$app_rel_path"
}

wait_and_export_notarized() {
    local archive_path="$1"
    local export_target="$2"
    local start_ts now_ts elapsed output rc

    if [[ ! -d "$archive_path" ]]; then
        echo "错误: 找不到归档目录: $archive_path" >&2
        exit 1
    fi
    mkdir -p "$export_target"
    start_ts="$(date +%s)"

    echo ">>> 等待 Apple 公证完成并导出 stapled App 到: $export_target"
    while true; do
        set +e
        output="$(xcodebuild -exportNotarizedApp -archivePath "$archive_path" -exportPath "$export_target" 2>&1)"
        rc=$?
        set -e

        if [[ "$rc" -eq 0 ]]; then
            echo "$output"
            break
        fi

        # 检查是否已被 Apple 明确拒绝，避免无意义等待
        if ! check_submission_rejection "$archive_path"; then
            exit 1
        fi

        now_ts="$(date +%s)"
        elapsed=$((now_ts - start_ts))
        if [[ "$elapsed" -ge "$TIMEOUT_SECONDS" ]]; then
            echo "错误: 等待 Apple 公证超时（${TIMEOUT_SECONDS}s）。最后一次输出：" >&2
            echo "$output" >&2
            exit 1
        fi

        echo ">>> 公证处理中（已等待 ${elapsed}s / ${TIMEOUT_SECONDS}s），${POLL_INTERVAL}s 后重试..."
        sleep "$POLL_INTERVAL"
    done
}

verify_exported_app() {
    local app_path="$1"
    local version build bundle_id

    if [[ ! -d "$app_path" ]]; then
        echo "错误: 找不到导出的 App Bundle: $app_path" >&2
        exit 1
    fi

    version="$(read_info_plist_value "$app_path/Contents/Info.plist" "CFBundleShortVersionString")"
    build="$(read_info_plist_value "$app_path/Contents/Info.plist" "CFBundleVersion")"
    bundle_id="$(read_info_plist_value "$app_path/Contents/Info.plist" "CFBundleIdentifier")"

    echo ">>> 校验导出产物: $app_path ($bundle_id $version build $build)"
    codesign --verify --deep --strict --verbose=2 "$app_path"
    xcrun stapler validate "$app_path"
    spctl -a -vv "$app_path"
}

# ── 模式 1：仅同步已有归档的 Organizer 状态 ───────────────────────────────────
if [[ -n "$SYNC_ONLY_ARCHIVE" ]]; then
    sync_organizer_status "$SYNC_ONLY_ARCHIVE"
    exit 0
fi

# ── 模式 2：对已有归档等待公证、导出并同步 Organizer 状态 ─────────────────────
if [[ -n "$EXPORT_EXISTING_ARCHIVE" ]]; then
    ARCHIVE_PATH="$EXPORT_EXISTING_ARCHIVE"
    if [[ "$NO_EXPORT" == true ]]; then
        EFFECTIVE_EXPORT_DIR="$(make_temp_dir)"
    else
        EFFECTIVE_EXPORT_DIR="$EXPORT_DIR"
    fi

    wait_and_export_notarized "$ARCHIVE_PATH" "$EFFECTIVE_EXPORT_DIR"
    sync_organizer_status "$ARCHIVE_PATH"

    if [[ "$NO_EXPORT" == false ]]; then
        APP_BASENAME="$(archive_app_basename "$ARCHIVE_PATH")"
        verify_exported_app "$EFFECTIVE_EXPORT_DIR/$APP_BASENAME"
    fi
    exit 0
fi

# ── 模式 3：完整 Archive -> Upload -> Notarize -> Sync Organizer -> Export ────
resolve_signing_config
generate_xcode_project
resolve_xcode_build_metadata "Release"

if [[ -z "$ARCHIVE_PATH" ]]; then
    ARCHIVE_PATH="$(default_archive_path)"
fi
mkdir -p "$(dirname "$ARCHIVE_PATH")"

echo "═══════════════════════════════════════════════"
echo "  $APP_DISPLAY_NAME — Xcode Archive & Notarize"
echo "  Signing Identity: $SIGN_IDENTITY"
echo "  Team ID: $TEAM_ID"
echo "  Archive: $ARCHIVE_PATH"
echo "═══════════════════════════════════════════════"

cd "$REPO_ROOT"
xcodebuild \
    -project "$PROJECT" \
    -scheme "$SCHEME" \
    -configuration Release \
    -destination 'generic/platform=macOS' \
    -archivePath "$ARCHIVE_PATH" \
    archive \
    DEVELOPMENT_TEAM="$TEAM_ID" \
    CODE_SIGN_STYLE=Manual \
    CODE_SIGN_IDENTITY="$SIGN_IDENTITY" \
    ENABLE_HARDENED_RUNTIME=YES \
    OTHER_CODE_SIGN_FLAGS="--timestamp --options=runtime"

ARCHIVED_APP="$ARCHIVE_PATH/Products/Applications/$APP_NAME.app"
echo ">>> 校验归档内签名: $ARCHIVED_APP"
codesign --verify --deep --strict --verbose=2 "$ARCHIVED_APP"

if [[ "$ARCHIVE_ONLY" == true ]]; then
    echo ">>> 已完成归档（未上传公证）: $ARCHIVE_PATH"
    exit 0
fi

TEMP_WORK_DIR="$(make_temp_dir)"
EXPORT_OPTIONS_PLIST="$TEMP_WORK_DIR/ExportOptions.plist"
cat >"$EXPORT_OPTIONS_PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>destination</key>
    <string>upload</string>
    <key>method</key>
    <string>developer-id</string>
    <key>signingStyle</key>
    <string>automatic</string>
    <key>teamID</key>
    <string>$TEAM_ID</string>
</dict>
</plist>
EOF

echo ">>> 上传归档到 Apple Developer ID 公证服务..."
xcodebuild \
    -exportArchive \
    -archivePath "$ARCHIVE_PATH" \
    -exportOptionsPlist "$EXPORT_OPTIONS_PLIST" \
    -allowProvisioningUpdates

if [[ "$NO_EXPORT" == true ]]; then
    EFFECTIVE_EXPORT_DIR="$(make_temp_dir)"
else
    EFFECTIVE_EXPORT_DIR="$EXPORT_DIR"
fi

wait_and_export_notarized "$ARCHIVE_PATH" "$EFFECTIVE_EXPORT_DIR"
sync_organizer_status "$ARCHIVE_PATH"

if [[ "$NO_EXPORT" == false ]]; then
    EXPORTED_APP="$EFFECTIVE_EXPORT_DIR/$APP_NAME.app"
    verify_exported_app "$EXPORTED_APP"
    echo ""
    echo "═══════════════════════════════════════════════"
    echo "  公证与导出完成（已兼容 Xcode Organizer）"
    echo "  Archive: $ARCHIVE_PATH"
    echo "  App:     $EXPORTED_APP"
    echo "═══════════════════════════════════════════════"
else
    echo ""
    echo "═══════════════════════════════════════════════"
    echo "  公证完成（已同步 Xcode Organizer 状态）"
    echo "  Archive: $ARCHIVE_PATH"
    echo "═══════════════════════════════════════════════"
fi
