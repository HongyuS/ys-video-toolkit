#!/usr/bin/env bash
# shellcheck shell=bash

read_info_plist_value() {
    local plist_file="$1"
    local key="$2"

    if [ ! -x /usr/libexec/PlistBuddy ]; then
        echo "错误: 缺少 /usr/libexec/PlistBuddy，无法读取 Info.plist" >&2
        return 1
    fi

    /usr/libexec/PlistBuddy -c "Print :$key" "$plist_file" 2>/dev/null
}

load_app_metadata() {
    local project_dir="$1"
    local display_name

    INFO_PLIST="$project_dir/Resources/Info.plist"
    if [ ! -f "$INFO_PLIST" ]; then
        echo "错误: 找不到 Info.plist: $INFO_PLIST" >&2
        return 1
    fi
    export INFO_PLIST

    APP_NAME="$(read_info_plist_value "$INFO_PLIST" "CFBundleName")" || {
        echo "错误: 无法从 $INFO_PLIST 读取 CFBundleName" >&2
        return 1
    }
    EXECUTABLE="$(read_info_plist_value "$INFO_PLIST" "CFBundleExecutable")" || {
        echo "错误: 无法从 $INFO_PLIST 读取 CFBundleExecutable" >&2
        return 1
    }

    display_name="$(read_info_plist_value "$INFO_PLIST" "CFBundleDisplayName" 2>/dev/null || true)"
    APP_DISPLAY_NAME="${display_name:-$APP_NAME}"

    export APP_NAME
    export EXECUTABLE
    export APP_DISPLAY_NAME
}

app_bundle_path_for_config() {
    local project_dir="$1"
    local build_config="$2"

    echo "$project_dir/.build/$build_config/$APP_NAME.app"
}

print_bundle_symlink_note() {
    local bundle_path="$1"
    local bundle_dir bundle_dir_resolved bundle_resolved

    bundle_dir="$(dirname "$bundle_path")"
    bundle_dir_resolved="$(cd "$bundle_dir" && pwd -P)"
    bundle_resolved="$bundle_dir_resolved/$(basename "$bundle_path")"

    if [ "$bundle_resolved" != "$bundle_path" ]; then
        echo ">>> SwiftPM 路径说明:"
        echo "    $bundle_dir 是 $bundle_dir_resolved 的符号链接"
        echo "    当前 App Bundle 实际路径: $bundle_resolved"
    fi
}
