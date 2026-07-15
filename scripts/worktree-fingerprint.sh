#!/usr/bin/env bash

set -euo pipefail

VERSION='nebula-worktree-v1'
TMP_ROOT=
TMP_ROOT_OWNED=0

die() {
    printf '工作树指纹错误：%s\n' "$1" >&2
    exit 1
}

if [[ $# -ne 0 ]]; then
    die '此命令不接受参数。'
fi

for command_name in git mkdir readlink realpath sha256sum sort; do
    if ! command -v "$command_name" >/dev/null 2>&1; then
        die "缺少必需命令：$command_name"
    fi
done

if ! REPO_ROOT=$(git rev-parse --show-toplevel 2>/dev/null); then
    die '当前目录不在 Git 工作树中。'
fi
if ! REPO_ROOT=$(realpath -- "$REPO_ROOT"); then
    die '无法解析 Git 工作树根目录。'
fi
if ! OBJECT_FORMAT=$(git -C "$REPO_ROOT" rev-parse --show-object-format 2>/dev/null); then
    die '无法读取 Git object format。'
fi
case "$OBJECT_FORMAT" in
    sha1|sha256)
        ;;
    *)
        die "不支持的 Git object format：$OBJECT_FORMAT"
        ;;
esac

path_is_in_repo() {
    case "$1" in
        "$REPO_ROOT"|"$REPO_ROOT"/*)
            return 0
            ;;
        *)
            return 1
            ;;
    esac
}

create_tmp_root_in() {
    local parent=$1
    local attempt
    local candidate
    local resolved

    for ((attempt = 1; attempt <= 16; attempt++)); do
        candidate="$parent/nebula-worktree.$$.${RANDOM}.${RANDOM}"
        if [[ -e "$candidate" || -L "$candidate" ]]; then
            continue
        fi

        TMP_ROOT_OWNED=0
        TMP_ROOT=$candidate
        if mkdir -m 700 -- "$TMP_ROOT" 2>/dev/null; then
            TMP_ROOT_OWNED=1
            if ! resolved=$(realpath -- "$TMP_ROOT") || [[ -z "$resolved" ]]; then
                printf '工作树指纹错误：无法解析新建的临时目录。\n' >&2
                return 1
            fi
            if path_is_in_repo "$resolved"; then
                printf '工作树指纹错误：临时目录不能位于仓库内。\n' >&2
                return 1
            fi
            TMP_ROOT=$resolved
            return 0
        fi
        TMP_ROOT=
        TMP_ROOT_OWNED=0
    done

    return 2
}

create_tmp_root() {
    local requested_parent
    local fallback_parent
    local selected_parent
    local create_status

    requested_parent=${TMPDIR:-/tmp}
    if ! requested_parent=$(realpath -m -- "$requested_parent" 2>/dev/null); then
        requested_parent=
    fi
    if ! fallback_parent=$(realpath -m -- /tmp 2>/dev/null); then
        printf '工作树指纹错误：无法解析 /tmp。\n' >&2
        return 1
    fi

    selected_parent=$requested_parent
    if [[ -z "$selected_parent" ]] || path_is_in_repo "$selected_parent"; then
        selected_parent=$fallback_parent
    fi
    if path_is_in_repo "$selected_parent"; then
        printf '工作树指纹错误：无法选择仓库外临时目录。\n' >&2
        return 1
    fi

    if create_tmp_root_in "$selected_parent"; then
        return 0
    else
        create_status=$?
    fi
    if [[ "$create_status" -ne 2 ]]; then
        return 1
    fi

    if [[ "$selected_parent" == "$fallback_parent" ]] || path_is_in_repo "$fallback_parent"; then
        printf '工作树指纹错误：无法创建仓库外临时目录。\n' >&2
        return 1
    fi
    if create_tmp_root_in "$fallback_parent"; then
        return 0
    else
        create_status=$?
    fi
    if [[ "$create_status" -eq 2 ]]; then
        printf '工作树指纹错误：无法在 /tmp 创建仓库外临时目录。\n' >&2
    fi
    return 1
}

cleanup() {
    if [[ "$TMP_ROOT_OWNED" -eq 1 && -n "$TMP_ROOT" && -e "$TMP_ROOT" ]]; then
        if ! rm -rf -- "$TMP_ROOT"; then
            printf '工作树指纹错误：无法清理临时目录。\n' >&2
            return 1
        fi
    fi
    TMP_ROOT=
    TMP_ROOT_OWNED=0
}

cleanup_on_exit() {
    local status=$?

    trap - EXIT
    if ! cleanup && [[ "$status" -eq 0 ]]; then
        status=1
    fi
    exit "$status"
}

trap cleanup_on_exit EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM

if ! create_tmp_root; then
    exit 1
fi
TEMP_INDEX="$TMP_ROOT/index"
TEMP_OBJECTS="$TMP_ROOT/objects"
PATH_LIST="$TMP_ROOT/paths"
INDEX_INFO="$TMP_ROOT/index-info"
OBJECT_ID_FILE="$TMP_ROOT/object-id"
SYMLINK_INPUT="$TMP_ROOT/symlink-input"
if ! mkdir -- "$TEMP_OBJECTS"; then
    die '无法创建隔离 Git objects 目录。'
fi

isolated_git() {
    GIT_INDEX_FILE="$TEMP_INDEX" \
        GIT_OBJECT_DIRECTORY="$TEMP_OBJECTS" \
        git -C "$REPO_ROOT" "$@"
}

if ! isolated_git read-tree --empty; then
    die '无法用空树初始化隔离 index。'
fi

if ! git -C "$REPO_ROOT" ls-files -z --cached --others --exclude-standard |
    LC_ALL=C sort -z -u >"$PATH_LIST"; then
    die '无法枚举非忽略的 tracked 与 untracked 路径。'
fi
: >"$INDEX_INFO"
while IFS= read -r -d '' path; do
    absolute_path="$REPO_ROOT/$path"
    if [[ ! -e "$absolute_path" && ! -L "$absolute_path" ]]; then
        continue
    fi

    if [[ -L "$absolute_path" ]]; then
        mode=120000
        if ! readlink -n -- "$absolute_path" >"$SYMLINK_INPUT"; then
            die '无法读取符号链接目标。'
        fi
        if ! isolated_git hash-object -w --stdin \
            <"$SYMLINK_INPUT" >"$OBJECT_ID_FILE"; then
            die '无法哈希工作树文件。'
        fi
    elif [[ -f "$absolute_path" ]]; then
        if [[ -x "$absolute_path" ]]; then
            mode=100755
        else
            mode=100644
        fi
        if ! isolated_git hash-object -w --stdin \
            <"$absolute_path" >"$OBJECT_ID_FILE"; then
            die '无法哈希工作树文件。'
        fi
    else
        printf -v display_path '%q' "$path"
        die "不支持的工作树文件类型：$display_path"
    fi
    if ! IFS= read -r object_id <"$OBJECT_ID_FILE"; then
        die '无法读取隔离 Git object id。'
    fi
    printf '%s %s\t%s\0' "$mode" "$object_id" "$path" >>"$INDEX_INFO"
done <"$PATH_LIST"

if ! isolated_git update-index -z --index-info <"$INDEX_INFO"; then
    die '无法把工作树记录写入隔离 index。'
fi
if ! TREE_ID=$(isolated_git write-tree); then
    die '无法从隔离 index 写出 tree。'
fi
case "$OBJECT_FORMAT" in
    sha1)
        [[ "$TREE_ID" =~ ^[0-9a-f]{40}$ ]] || die '生成了非法的 SHA-1 tree id。'
        ;;
    sha256)
        [[ "$TREE_ID" =~ ^[0-9a-f]{64}$ ]] || die '生成了非法的 SHA-256 tree id。'
        ;;
esac

if ! DIGEST=$(printf '%s\0%s\0%s\0' "$VERSION" "$OBJECT_FORMAT" "$TREE_ID" |
    sha256sum); then
    die '无法计算 canonical record 的 SHA-256。'
fi
DIGEST=${DIGEST%% *}
[[ "$DIGEST" =~ ^[0-9a-f]{64}$ ]] || die '生成了非法的 SHA-256 指纹。'

if ! cleanup; then
    exit 1
fi
trap - EXIT
printf '%s sha256=%s object_format=%s tree=%s\n' \
    "$VERSION" "$DIGEST" "$OBJECT_FORMAT" "$TREE_ID"
