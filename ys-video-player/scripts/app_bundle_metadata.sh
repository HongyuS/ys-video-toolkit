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

canonical_build_config() {
    local build_config="$1"

    case "$build_config" in
    debug | Debug) echo "Debug" ;;
    release | Release) echo "Release" ;;
    *)
        echo "错误: 不支持的构建配置 '$build_config'，仅支持 Debug / Release" >&2
        return 1
        ;;
    esac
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

load_xcode_project_metadata() {
    local project_dir="$1"

    REPO_ROOT="$(cd "$project_dir/.." && pwd)"
    PROJECT_SPEC="$REPO_ROOT/project.yml"
    PROJECT="$REPO_ROOT/YSVideoPlayer.xcodeproj"
    SCHEME="YSVideoPlayerApp"

    export REPO_ROOT
    export PROJECT_SPEC
    export PROJECT
    export SCHEME
}

require_cli() {
    local cli_name="$1"

    if ! command -v "$cli_name" >/dev/null 2>&1; then
        echo "错误: 缺少命令 $cli_name，请先安装后再运行" >&2
        return 1
    fi
}

generate_xcode_project() {
    require_cli xcodegen

    if [ ! -f "$PROJECT_SPEC" ]; then
        echo "错误: 找不到 XcodeGen 规格文件: $PROJECT_SPEC" >&2
        return 1
    fi

    echo ">>> 使用 XcodeGen 生成 Xcode Project..."
    (
        cd "$REPO_ROOT" || exit
        xcodegen generate --spec "$PROJECT_SPEC"
    )
}

xcode_build_setting() {
    local build_config setting_name

    build_config="$(canonical_build_config "$1")"
    setting_name="$2"

    xcodebuild \
        -project "$PROJECT" \
        -scheme "$SCHEME" \
        -configuration "$build_config" \
        -showBuildSettings 2>/dev/null |
        awk -F ' = ' -v key="$setting_name" '$1 ~ "[[:space:]]" key "$" { print $2; exit }'
}

derived_data_dir_for_config() {
    local build_config build_dir

    build_config="$(canonical_build_config "$1")"
    build_dir="$(xcode_build_setting "$build_config" "BUILD_DIR")"
    echo "${build_dir%/Build/Products}"
}

resolve_xcode_build_metadata() {
    local build_config product_name executable_name

    build_config="$(canonical_build_config "$1")"
    product_name="$(xcode_build_setting "$build_config" "PRODUCT_NAME")"
    executable_name="$(xcode_build_setting "$build_config" "EXECUTABLE_NAME")"

    if [ -n "$product_name" ]; then
        APP_NAME="$product_name"
    fi

    if [ -n "$executable_name" ]; then
        EXECUTABLE="$executable_name"
    fi

    export APP_NAME
    export EXECUTABLE
}

app_bundle_path_for_config() {
    local _project_dir="$1"
    local build_config built_products_dir full_product_name

    build_config="$(canonical_build_config "$2")"
    built_products_dir="$(xcode_build_setting "$build_config" "BUILT_PRODUCTS_DIR")"
    full_product_name="$(xcode_build_setting "$build_config" "FULL_PRODUCT_NAME")"
    echo "$built_products_dir/$full_product_name"
}

print_bundle_symlink_note() {
    local bundle_path="$1"

    echo ">>> App Bundle 路径: $bundle_path"
}
