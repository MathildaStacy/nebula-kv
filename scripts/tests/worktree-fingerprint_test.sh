#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
REPO_ROOT=$(realpath -- "$SCRIPT_DIR/../..")
SCRIPT_UNDER_TEST="$REPO_ROOT/scripts/worktree-fingerprint.sh"

create_tmp_root() {
    local raw
    local resolved

    if ! raw=$(mktemp -d 2>/dev/null); then
        if ! raw=$(TMPDIR=/tmp mktemp -d 2>/dev/null); then
            printf '工作树指纹测试失败：无法创建临时目录。\n' >&2
            return 1
        fi
    fi
    if ! resolved=$(realpath -- "$raw"); then
        rm -rf -- "$raw"
        printf '工作树指纹测试失败：无法解析临时目录。\n' >&2
        return 1
    fi

    case "$resolved" in
        "$REPO_ROOT"|"$REPO_ROOT"/*)
            rm -rf -- "$resolved"
            if ! raw=$(TMPDIR=/tmp mktemp -d 2>/dev/null); then
                printf '工作树指纹测试失败：TMPDIR 位于仓库内，且无法在 /tmp 创建隔离目录。\n' >&2
                return 1
            fi
            if ! resolved=$(realpath -- "$raw"); then
                rm -rf -- "$raw"
                printf '工作树指纹测试失败：无法解析 /tmp 中的隔离目录。\n' >&2
                return 1
            fi
            ;;
    esac

    case "$resolved" in
        "$REPO_ROOT"|"$REPO_ROOT"/*)
            rm -rf -- "$resolved"
            printf '工作树指纹测试失败：临时目录不能位于仓库内。\n' >&2
            return 1
            ;;
    esac

    printf '%s\n' "$resolved"
}

if ! TMP_ROOT=$(create_tmp_root); then
    exit 1
fi
FIXTURE="$TMP_ROOT/repository"
TEST_TOTAL=0
TEST_PASSED=0
INVOCATION_INDEX=0
ERROR_SCENARIOS=0
LAST_OUTPUT=
SIDE_EFFECT_COUNTER_PATH=
LAST_SIDE_EFFECT_COUNTER_CHANGED=0

cleanup() {
    rm -rf -- "$TMP_ROOT"
}
trap cleanup EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM

fail() {
    printf '工作树指纹测试失败：%s\n' "$1" >&2
    exit 1
}

expect_equal() {
    local name=$1
    local expected=$2
    local actual=$3

    TEST_TOTAL=$((TEST_TOTAL + 1))
    if [[ "$actual" != "$expected" ]]; then
        fail "$name：两个指纹应相同"
    fi
    TEST_PASSED=$((TEST_PASSED + 1))
}

expect_different() {
    local name=$1
    local previous=$2
    local current=$3

    TEST_TOTAL=$((TEST_TOTAL + 1))
    if [[ "$current" == "$previous" ]]; then
        fail "$name：工作树变化后指纹未改变"
    fi
    TEST_PASSED=$((TEST_PASSED + 1))
}

file_sha256() {
    local result

    result=$(sha256sum -- "$1")
    printf '%s\n' "${result%% *}"
}

index_snapshot_sha256() {
    if [[ -e "$1" || -L "$1" ]]; then
        printf 'present:%s\n' "$(file_sha256 "$1")"
    else
        printf 'absent\n'
    fi
}

objects_listing_sha256() {
    find "$1" -mindepth 1 -printf '%y %m %P\0' | LC_ALL=C sort -z | sha256sum | awk '{print $1}'
}

objects_content_sha256() {
    find "$1" -type f -print0 |
        LC_ALL=C sort -z |
        while IFS= read -r -d '' object; do
            printf '%s\0%s\0' "${object#"$1"/}" "$(file_sha256 "$object")"
        done |
        sha256sum | awk '{print $1}'
}

worktree_snapshot_sha256() {
    local root=$1

    find "$root" -mindepth 1 \
        \( -path "$root/.git" -o -path "$root/.git/*" \) -prune -o -print0 |
        LC_ALL=C sort -z |
        while IFS= read -r -d '' entry; do
            relative=${entry#"$root"/}
            mode=$(stat -c '%a' -- "$entry")
            if [[ -L "$entry" ]]; then
                printf '%s\0symlink\0%s\0' "$relative" "$mode"
                readlink -z -- "$entry"
            elif [[ -f "$entry" ]]; then
                size=$(stat -c '%s' -- "$entry")
                printf '%s\0regular\0%s\0%s\0' "$relative" "$mode" "$size"
                cat -- "$entry"
                printf '\0'
            elif [[ -d "$entry" ]]; then
                printf '%s\0directory\0%s\0' "$relative" "$mode"
            else
                type=$(stat -c '%F' -- "$entry")
                printf '%s\0%s\0%s\0' "$relative" "$type" "$mode"
            fi
        done |
        sha256sum | awk '{print $1}'
}

git_status_sha256() {
    git -C "$1" status --short --untracked-files=all -z |
        sha256sum | awk '{print $1}'
}

repo_state_sha256() {
    local root=$1
    local git_dir
    local objects_dir

    git_dir=$(git -C "$root" rev-parse --absolute-git-dir)
    objects_dir=$(realpath -- "$git_dir/objects")
    printf 'index\0%s\0objects-listing\0%s\0objects-content\0%s\0worktree\0%s\0status\0%s\0' \
        "$(index_snapshot_sha256 "$git_dir/index")" \
        "$(objects_listing_sha256 "$objects_dir")" \
        "$(objects_content_sha256 "$objects_dir")" \
        "$(worktree_snapshot_sha256 "$root")" \
        "$(git_status_sha256 "$root")" |
        sha256sum | awk '{print $1}'
}

configure_fixture_repo() {
    git -C "$1" config user.name 'NebulaKV Test'
    git -C "$1" config user.email 'test@nebula.invalid'
    git -C "$1" config commit.gpgSign false
    git -C "$1" config core.fileMode true
    git -C "$1" config core.autocrlf false
    git -C "$1" config core.safecrlf false
}

init_fixture_repo() {
    local root=$1
    local object_format=$2

    git init -q --object-format="$object_format" "$root"
    configure_fixture_repo "$root"
}

run_fingerprint() {
    local name=$1
    local working_directory=$2
    local requested_tmpdir=${3:-}
    local git_wrapper_dir=${4:-}
    local real_git=${5:-}
    local git_call_log=${6:-}
    local git_dir
    local index_path
    local objects_dir
    local index_before
    local index_after
    local listing_before
    local listing_after
    local contents_before
    local contents_after
    local worktree_root
    local worktree_before
    local worktree_after
    local status_before
    local status_after
    local output_file
    local error_file
    local status
    local side_effect_before=
    local side_effect_after=
    local -a output_lines

    INVOCATION_INDEX=$((INVOCATION_INDEX + 1))
    output_file="$TMP_ROOT/output-$INVOCATION_INDEX.log"
    error_file="$TMP_ROOT/error-$INVOCATION_INDEX.log"
    git_dir=$(git -C "$working_directory" rev-parse --absolute-git-dir)
    worktree_root=$(git -C "$working_directory" rev-parse --show-toplevel)
    worktree_root=$(realpath -- "$worktree_root")
    index_path="$git_dir/index"
    objects_dir=$(realpath -- "$git_dir/objects")
    index_before=$(index_snapshot_sha256 "$index_path")
    listing_before=$(objects_listing_sha256 "$objects_dir")
    contents_before=$(objects_content_sha256 "$objects_dir")
    worktree_before=$(worktree_snapshot_sha256 "$worktree_root")
    status_before=$(git_status_sha256 "$worktree_root")
    LAST_SIDE_EFFECT_COUNTER_CHANGED=0
    if [[ -n "$SIDE_EFFECT_COUNTER_PATH" ]]; then
        printf '0\n' >"$SIDE_EFFECT_COUNTER_PATH"
        side_effect_before=$(file_sha256 "$SIDE_EFFECT_COUNTER_PATH")
    fi

    if [[ -n "$git_wrapper_dir" && -n "$requested_tmpdir" ]]; then
        if (cd -- "$working_directory" && \
            PATH="$git_wrapper_dir:$PATH" \
            NEBULA_TEST_REAL_GIT="$real_git" \
            NEBULA_TEST_GIT_CALL_LOG="$git_call_log" \
            TMPDIR="$requested_tmpdir" "$SCRIPT_UNDER_TEST") \
            >"$output_file" 2>"$error_file"; then
            status=0
        else
            status=$?
        fi
    elif [[ -n "$git_wrapper_dir" ]]; then
        if (cd -- "$working_directory" && \
            PATH="$git_wrapper_dir:$PATH" \
            NEBULA_TEST_REAL_GIT="$real_git" \
            NEBULA_TEST_GIT_CALL_LOG="$git_call_log" \
            "$SCRIPT_UNDER_TEST") >"$output_file" 2>"$error_file"; then
            status=0
        else
            status=$?
        fi
    elif [[ -n "$requested_tmpdir" ]]; then
        if (cd -- "$working_directory" && TMPDIR="$requested_tmpdir" "$SCRIPT_UNDER_TEST") \
            >"$output_file" 2>"$error_file"; then
            status=0
        else
            status=$?
        fi
    elif (cd -- "$working_directory" && "$SCRIPT_UNDER_TEST") \
        >"$output_file" 2>"$error_file"; then
        status=0
    else
        status=$?
    fi
    if [[ -n "$SIDE_EFFECT_COUNTER_PATH" ]]; then
        side_effect_after=$(file_sha256 "$SIDE_EFFECT_COUNTER_PATH")
        if [[ "$side_effect_after" != "$side_effect_before" ]]; then
            LAST_SIDE_EFFECT_COUNTER_CHANGED=1
        fi
    fi

    index_after=$(index_snapshot_sha256 "$index_path")
    listing_after=$(objects_listing_sha256 "$objects_dir")
    contents_after=$(objects_content_sha256 "$objects_dir")
    worktree_after=$(worktree_snapshot_sha256 "$worktree_root")
    status_after=$(git_status_sha256 "$worktree_root")
    if [[ "$index_after" != "$index_before" ]]; then
        fail "$name：生产脚本修改了真实 Git index"
    fi
    if [[ "$listing_after" != "$listing_before" ]]; then
        fail "$name：生产脚本修改了真实 Git objects 目录清单"
    fi
    if [[ "$contents_after" != "$contents_before" ]]; then
        fail "$name：生产脚本修改了真实 Git objects 内容"
    fi
    if [[ "$worktree_after" != "$worktree_before" ]]; then
        fail "$name：生产脚本修改了真实 worktree"
    fi
    if [[ "$status_after" != "$status_before" ]]; then
        fail "$name：生产脚本修改了 git status 原始状态"
    fi
    if [[ "$status" -ne 0 ]]; then
        sed -n '1,120p' -- "$error_file" >&2
        fail "$name：生产脚本退出码为 $status"
    fi
    if [[ -s "$error_file" ]]; then
        sed -n '1,120p' -- "$error_file" >&2
        fail "$name：成功调用不应写入标准错误"
    fi

    mapfile -t output_lines <"$output_file"
    if [[ ${#output_lines[@]} -ne 1 ]]; then
        fail "$name：标准输出必须恰好一行"
    fi
    LAST_OUTPUT=${output_lines[0]}
}

check_output_format() {
    local name=$1
    local output=$2
    local expected_object_format=$3
    local digest
    local object_format
    local tree
    local expected_digest

    TEST_TOTAL=$((TEST_TOTAL + 1))
    if [[ ! "$output" =~ ^nebula-worktree-v1\ sha256=([0-9a-f]{64})\ object_format=(sha1|sha256)\ tree=([0-9a-f]+)$ ]]; then
        fail "输出格式不符合版本化单行契约：$output"
    fi
    digest=${BASH_REMATCH[1]}
    object_format=${BASH_REMATCH[2]}
    tree=${BASH_REMATCH[3]}
    if [[ "$object_format" != "$expected_object_format" ]]; then
        fail "$name：object_format=$object_format，预期 $expected_object_format"
    fi
    case "$object_format" in
        sha1)
            [[ "$tree" =~ ^[0-9a-f]{40}$ ]] || fail 'SHA-1 仓库的 tree id 长度不是 40'
            ;;
        sha256)
            [[ "$tree" =~ ^[0-9a-f]{64}$ ]] || fail 'SHA-256 仓库的 tree id 长度不是 64'
            ;;
    esac
    expected_digest=$(printf '%s\0%s\0%s\0' 'nebula-worktree-v1' "$object_format" "$tree" |
        sha256sum | awk '{print $1}')
    if [[ "$digest" != "$expected_digest" ]]; then
        fail 'sha256 字段不是版本、object format 与 tree id 的 NUL 分隔 canonical record 哈希'
    fi
    TEST_PASSED=$((TEST_PASSED + 1))
}

check_failure_result() {
    local name=$1
    local status=$2
    local expected_status=$3
    local keyword=$4
    local output_file=$5
    local error_file=$6
    local tmp_parent=${7:-}

    TEST_TOTAL=$((TEST_TOTAL + 1))
    if [[ "$status" -ne "$expected_status" ]]; then
        sed -n '1,120p' -- "$error_file" >&2
        fail "$name：退出码为 $status，预期 $expected_status"
    fi
    if [[ -s "$output_file" ]]; then
        sed -n '1,120p' -- "$output_file" >&2
        fail "$name：失败调用不应写入标准输出"
    fi
    if [[ -n "$keyword" ]] && ! grep -Fq -- "$keyword" "$error_file"; then
        sed -n '1,120p' -- "$error_file" >&2
        fail "$name：中文诊断未包含“$keyword”"
    fi
    if [[ -n "$tmp_parent" ]] &&
        find "$tmp_parent" -mindepth 1 -print -quit | grep -q .; then
        find "$tmp_parent" -mindepth 1 -maxdepth 2 -print >&2
        fail "$name：专用 TMPDIR 遗留了临时内容"
    fi
    TEST_PASSED=$((TEST_PASSED + 1))
    ERROR_SCENARIOS=$((ERROR_SCENARIOS + 1))
}

run_raw_eol_regression() {
    local root="$TMP_ROOT/raw-eol-repository"
    local lf_fingerprint

    init_fixture_repo "$root" sha1
    printf '* text eol=lf\n' >"$root/.gitattributes"
    printf 'line one\nline two\n' >"$root/tracked.txt"
    git -C "$root" add -- .gitattributes tracked.txt
    git -C "$root" commit -q -m 'raw EOL fixture baseline'

    run_fingerprint 'LF 原始字节' "$root"
    lf_fingerprint=$LAST_OUTPUT
    printf 'line one\r\nline two\r\n' >"$root/tracked.txt"
    run_fingerprint 'CRLF 原始字节' "$root"
    expect_different '同一 tracked 文件的 LF 与 CRLF 原始字节' \
        "$lf_fingerprint" "$LAST_OUTPUT"
}

run_clean_filter_regression() {
    local root="$TMP_ROOT/constant-filter-repository"
    local filter_script="$TMP_ROOT/constant-clean-filter.sh"
    local counter="$TMP_ROOT/constant-clean-filter.counter"
    local filter_command
    local first_fingerprint
    local first_counter_changed
    local second_counter_changed
    local problems=

    init_fixture_repo "$root" sha1
    printf 'committed baseline\n' >"$root/filtered.txt"
    git -C "$root" add -- filtered.txt
    git -C "$root" commit -q -m 'constant filter content baseline'
    printf 'filtered.txt filter=constant-output\n' >"$root/.gitattributes"
    git -C "$root" add -- .gitattributes
    git -C "$root" commit -q -m 'constant filter attributes baseline'

    printf '%s\n' '#!/usr/bin/env bash' 'set -euo pipefail' >"$filter_script"
    printf 'COUNTER=%q\n' "$counter" >>"$filter_script"
    printf '%s\n' \
        'count=0' \
        'if [[ -f "$COUNTER" ]]; then IFS= read -r count <"$COUNTER"; fi' \
        'printf "%d\\n" "$((count + 1))" >"$COUNTER"' \
        'cat >/dev/null' \
        'printf "constant clean output\\n"' >>"$filter_script"
    chmod +x -- "$filter_script"
    printf -v filter_command '%q' "$filter_script"
    git -C "$root" config filter.constant-output.clean "$filter_command"
    git -C "$root" config filter.constant-output.required true
    printf '0\n' >"$counter"

    printf 'first raw bytes\n' >"$root/filtered.txt"
    SIDE_EFFECT_COUNTER_PATH=$counter
    run_fingerprint '成功 clean filter 第一次调用' "$root"
    first_fingerprint=$LAST_OUTPUT
    first_counter_changed=$LAST_SIDE_EFFECT_COUNTER_CHANGED
    printf 'second and different raw bytes\n' >"$root/filtered.txt"
    run_fingerprint '成功 clean filter 第二次调用' "$root"
    second_counter_changed=$LAST_SIDE_EFFECT_COUNTER_CHANGED
    SIDE_EFFECT_COUNTER_PATH=

    TEST_TOTAL=$((TEST_TOTAL + 1))
    if [[ "$LAST_OUTPUT" == "$first_fingerprint" ]]; then
        problems='不同原始字节产生相同指纹'
    fi
    if [[ "$first_counter_changed" -ne 0 || "$second_counter_changed" -ne 0 ]]; then
        if [[ -n "$problems" ]]; then
            problems="$problems；"
        fi
        problems="${problems}生产调用执行了 clean filter 并修改外部 counter"
    fi
    if [[ -n "$problems" ]]; then
        fail "成功 clean filter 隔离：$problems"
    fi
    TEST_PASSED=$((TEST_PASSED + 1))
}

run_colon_path_regression() {
    local root="$TMP_ROOT/repository:with-colon"
    local first_fingerprint

    init_fixture_repo "$root" sha1
    printf 'colon path baseline\n' >"$root/content.txt"
    git -C "$root" add -- content.txt
    git -C "$root" commit -q -m 'colon path fixture baseline'
    run_fingerprint '含冒号仓库路径第一次调用' "$root"
    first_fingerprint=$LAST_OUTPUT
    run_fingerprint '含冒号仓库路径重复调用' "$root"
    expect_equal '含冒号仓库路径重复运行稳定' "$first_fingerprint" "$LAST_OUTPUT"
}

run_hash_object_failure_regression() {
    local root="$TMP_ROOT/hash-failure-repository"
    local wrapper_dir="$TMP_ROOT/hash-failure-wrapper"
    local tmp_parent="$TMP_ROOT/hash-failure-tmp"
    local real_git
    local output_file="$TMP_ROOT/hash-failure-output.log"
    local error_file="$TMP_ROOT/hash-failure-error.log"
    local state_before
    local state_after
    local status

    init_fixture_repo "$root" sha1
    printf 'hash failure baseline\n' >"$root/content.txt"
    git -C "$root" add -- content.txt
    git -C "$root" commit -q -m 'hash failure fixture baseline'
    printf 'hash failure changed bytes\n' >"$root/content.txt"
    mkdir -- "$wrapper_dir" "$tmp_parent"
    real_git=$(command -v git)
    printf '%s\n' \
        '#!/usr/bin/env bash' \
        'set -euo pipefail' \
        'for argument in "$@"; do' \
        '    if [[ "$argument" == hash-object ]]; then' \
        '        printf "模拟 hash-object 失败\\n" >&2' \
        '        exit 88' \
        '    fi' \
        'done' \
        'exec "$NEBULA_TEST_REAL_GIT" "$@"' >"$wrapper_dir/git"
    chmod +x -- "$wrapper_dir/git"

    state_before=$(repo_state_sha256 "$root")
    if (cd -- "$root" && \
        PATH="$wrapper_dir:$PATH" NEBULA_TEST_REAL_GIT="$real_git" \
        TMPDIR="$tmp_parent" "$SCRIPT_UNDER_TEST") \
        >"$output_file" 2>"$error_file"; then
        status=0
    else
        status=$?
    fi
    state_after=$(repo_state_sha256 "$root")
    [[ "$state_after" == "$state_before" ]] ||
        fail 'hash-object 失败：生产脚本修改了 fixture 状态'
    check_failure_result 'hash-object 失败' "$status" 1 '无法哈希工作树文件' \
        "$output_file" "$error_file" "$tmp_parent"
}

run_term_regression() {
    local root="$TMP_ROOT/term-repository"
    local wrapper_dir="$TMP_ROOT/term-wrapper"
    local tmp_parent="$TMP_ROOT/term-tmp"
    local real_git
    local output_file="$TMP_ROOT/term-output.log"
    local error_file="$TMP_ROOT/term-error.log"
    local state_before
    local state_after
    local status

    init_fixture_repo "$root" sha1
    printf 'term baseline\n' >"$root/content.txt"
    git -C "$root" add -- content.txt
    git -C "$root" commit -q -m 'TERM fixture baseline'
    printf 'term changed bytes\n' >"$root/content.txt"
    mkdir -- "$wrapper_dir" "$tmp_parent"
    real_git=$(command -v git)
    printf '%s\n' \
        '#!/usr/bin/env bash' \
        'set -euo pipefail' \
        'for argument in "$@"; do' \
        '    if [[ "$argument" == hash-object ]]; then' \
        '        kill -TERM "$PPID"' \
        '        exit 143' \
        '    fi' \
        'done' \
        'exec "$NEBULA_TEST_REAL_GIT" "$@"' >"$wrapper_dir/git"
    chmod +x -- "$wrapper_dir/git"

    state_before=$(repo_state_sha256 "$root")
    if (cd -- "$root" && \
        PATH="$wrapper_dir:$PATH" NEBULA_TEST_REAL_GIT="$real_git" \
        TMPDIR="$tmp_parent" "$SCRIPT_UNDER_TEST") \
        >"$output_file" 2>"$error_file"; then
        status=0
    else
        status=$?
    fi
    state_after=$(repo_state_sha256 "$root")
    [[ "$state_after" == "$state_before" ]] ||
        fail 'TERM 中断：生产脚本修改了 fixture 状态'
    check_failure_result 'TERM 中断' "$status" 143 '' "$output_file" "$error_file" \
        "$tmp_parent"
}

run_early_term_regression() {
    local root="$TMP_ROOT/early-term-repository"
    local wrapper_dir="$TMP_ROOT/early-term-wrapper"
    local tmp_parent="$TMP_ROOT/early-term-tmp"
    local real_realpath
    local output_file="$TMP_ROOT/early-term-output.log"
    local error_file="$TMP_ROOT/early-term-error.log"
    local state_before
    local state_after
    local status

    init_fixture_repo "$root" sha1
    printf 'early TERM baseline\n' >"$root/content.txt"
    git -C "$root" add -- content.txt
    git -C "$root" commit -q -m 'early TERM fixture baseline'
    mkdir -- "$wrapper_dir" "$tmp_parent"
    real_realpath=$(command -v realpath)
    printf '%s\n' \
        '#!/usr/bin/env bash' \
        'set -euo pipefail' \
        'if [[ "$#" -eq 2 && "$1" == -- && "$2" == "$NEBULA_TEST_TMP_PARENT/"* ]]; then' \
        '    kill -TERM "$NEBULA_TEST_SIGNAL_TARGET"' \
        '    exit 0' \
        'fi' \
        'exec "$NEBULA_TEST_REAL_REALPATH" "$@"' >"$wrapper_dir/realpath"
    chmod +x -- "$wrapper_dir/realpath"

    state_before=$(repo_state_sha256 "$root")
    if (cd -- "$root" && \
        PATH="$wrapper_dir:$PATH" \
        NEBULA_TEST_REAL_REALPATH="$real_realpath" \
        NEBULA_TEST_TMP_PARENT="$tmp_parent" \
        TMPDIR="$tmp_parent" \
        bash -c 'export NEBULA_TEST_SIGNAL_TARGET=$$; exec "$@"' \
        _ "$SCRIPT_UNDER_TEST") \
        >"$output_file" 2>"$error_file"; then
        status=0
    else
        status=$?
    fi
    state_after=$(repo_state_sha256 "$root")
    [[ "$state_after" == "$state_before" ]] ||
        fail '临时目录解析时 TERM 中断：生产脚本修改了 fixture 状态'
    check_failure_result '临时目录解析时 TERM 中断' "$status" 143 '' \
        "$output_file" "$error_file" "$tmp_parent"
}

run_mkdir_collision_term_regression() {
    local root="$TMP_ROOT/mkdir-collision-repository"
    local wrapper_dir="$TMP_ROOT/mkdir-collision-wrapper"
    local tmp_parent="$TMP_ROOT/mkdir-collision-tmp"
    local real_mkdir
    local collision_path_file="$TMP_ROOT/mkdir-collision-path.log"
    local output_file="$TMP_ROOT/mkdir-collision-output.log"
    local error_file="$TMP_ROOT/mkdir-collision-error.log"
    local collision_path
    local state_before
    local state_after
    local status

    init_fixture_repo "$root" sha1
    printf 'mkdir collision baseline\n' >"$root/content.txt"
    git -C "$root" add -- content.txt
    git -C "$root" commit -q -m 'mkdir collision fixture baseline'
    mkdir -- "$wrapper_dir" "$tmp_parent"
    real_mkdir=$(command -v mkdir)
    printf '%s\n' \
        '#!/usr/bin/env bash' \
        'set -euo pipefail' \
        'if [[ "$#" -eq 4 && "$1" == -m && "$2" == 700 && "$3" == -- &&' \
        '    "$4" == "$NEBULA_TEST_TMP_PARENT/nebula-worktree."* ]]; then' \
        '    "$NEBULA_TEST_REAL_MKDIR" -m 700 -- "$4"' \
        '    printf "external owner\\n" >"$4/external-marker"' \
        '    printf "%s\\n" "$4" >"$NEBULA_TEST_COLLISION_PATH_FILE"' \
        '    kill -TERM "$NEBULA_TEST_SIGNAL_TARGET"' \
        '    exit 1' \
        'fi' \
        'exec "$NEBULA_TEST_REAL_MKDIR" "$@"' >"$wrapper_dir/mkdir"
    chmod +x -- "$wrapper_dir/mkdir"

    state_before=$(repo_state_sha256 "$root")
    if (cd -- "$root" && \
        PATH="$wrapper_dir:$PATH" \
        NEBULA_TEST_REAL_MKDIR="$real_mkdir" \
        NEBULA_TEST_TMP_PARENT="$tmp_parent" \
        NEBULA_TEST_COLLISION_PATH_FILE="$collision_path_file" \
        TMPDIR="$tmp_parent" \
        bash -c 'export NEBULA_TEST_SIGNAL_TARGET=$$; exec "$@"' \
        _ "$SCRIPT_UNDER_TEST") \
        >"$output_file" 2>"$error_file"; then
        status=0
    else
        status=$?
    fi
    state_after=$(repo_state_sha256 "$root")
    [[ "$state_after" == "$state_before" ]] ||
        fail 'mkdir 碰撞时 TERM 中断：生产脚本修改了 fixture 状态'

    TEST_TOTAL=$((TEST_TOTAL + 1))
    if [[ "$status" -ne 143 ]]; then
        sed -n '1,120p' -- "$error_file" >&2
        fail "mkdir 碰撞时 TERM 中断：退出码为 $status，预期 143"
    fi
    if [[ -s "$output_file" ]]; then
        sed -n '1,120p' -- "$output_file" >&2
        fail 'mkdir 碰撞时 TERM 中断：失败调用不应写入标准输出'
    fi
    if [[ -s "$error_file" ]]; then
        sed -n '1,120p' -- "$error_file" >&2
        fail 'mkdir 碰撞时 TERM 中断：不应写入标准错误'
    fi
    if [[ ! -s "$collision_path_file" ]]; then
        fail 'mkdir 碰撞时 TERM 中断：wrapper 未记录外部目录'
    fi
    IFS= read -r collision_path <"$collision_path_file"
    if [[ ! -f "$collision_path/external-marker" ]] ||
        ! grep -Fxq -- 'external owner' "$collision_path/external-marker"; then
        fail 'mkdir 碰撞时 TERM 中断：生产脚本删除了非本进程拥有的 marker'
    fi

    rm -rf -- "$collision_path"
    if find "$tmp_parent" -mindepth 1 -print -quit | grep -q .; then
        find "$tmp_parent" -mindepth 1 -maxdepth 2 -print >&2
        fail 'mkdir 碰撞时 TERM 中断：测试未清理碰撞 fixture'
    fi
    TEST_PASSED=$((TEST_PASSED + 1))
    ERROR_SCENARIOS=$((ERROR_SCENARIOS + 1))
}

run_git_invocation_contract_regression() {
    local root="$TMP_ROOT/git-contract-repository"
    local wrapper_dir="$TMP_ROOT/git-contract-wrapper"
    local tmp_parent="$TMP_ROOT/git-contract-tmp"
    local real_git
    local git_call_log="$TMP_ROOT/git-contract-calls.log"

    init_fixture_repo "$root" sha1
    printf 'Git invocation contract baseline\n' >"$root/content.txt"
    git -C "$root" add -- content.txt
    git -C "$root" commit -q -m 'Git invocation contract fixture baseline'
    printf 'Git invocation contract changed bytes\n' >"$root/content.txt"
    mkdir -- "$wrapper_dir" "$tmp_parent"
    real_git=$(command -v git)
    printf '%s\n' \
        '#!/usr/bin/env bash' \
        'set -euo pipefail' \
        '{' \
        '    printf "alternate=%q argv=" "${GIT_ALTERNATE_OBJECT_DIRECTORIES:-}"' \
        '    printf " %q" "$@"' \
        '    printf "\\n"' \
        '} >>"$NEBULA_TEST_GIT_CALL_LOG"' \
        'if [[ -n ${GIT_ALTERNATE_OBJECT_DIRECTORIES:-} ]]; then' \
        '    printf "禁止使用 GIT_ALTERNATE_OBJECT_DIRECTORIES\\n" >&2' \
        '    exit 91' \
        'fi' \
        'has_hash_object=0' \
        'for argument in "$@"; do' \
        '    if [[ "$argument" == add ]]; then' \
        '        printf "禁止使用 git add\\n" >&2' \
        '        exit 92' \
        '    fi' \
        '    if [[ "$argument" == hash-object ]]; then' \
        '        has_hash_object=1' \
        '    fi' \
        'done' \
        'if [[ "$has_hash_object" -eq 1 ]]; then' \
        '    for argument in "$@"; do' \
        '        case "$argument" in' \
        '            --filters|--filters=*|--path|--path=*)' \
        '                printf "禁止 hash-object 使用 filters/path\\n" >&2' \
        '                exit 93' \
        '                ;;' \
        '        esac' \
        '    done' \
        'fi' \
        'exec "$NEBULA_TEST_REAL_GIT" "$@"' >"$wrapper_dir/git"
    chmod +x -- "$wrapper_dir/git"

    run_fingerprint 'Git 调用契约' "$root" "$tmp_parent" "$wrapper_dir" \
        "$real_git" "$git_call_log"

    TEST_TOTAL=$((TEST_TOTAL + 1))
    if [[ ! -s "$git_call_log" ]] || ! grep -Eq '(^| )hash-object( |$)' "$git_call_log"; then
        sed -n '1,120p' -- "$git_call_log" >&2
        fail 'Git 调用契约：未记录生产 hash-object 调用'
    fi
    if find "$tmp_parent" -mindepth 1 -print -quit | grep -q .; then
        find "$tmp_parent" -mindepth 1 -maxdepth 2 -print >&2
        fail 'Git 调用契约：成功调用遗留了临时内容'
    fi
    TEST_PASSED=$((TEST_PASSED + 1))
}

run_focused_regression() {
    case "$1" in
        raw-eol)
            run_raw_eol_regression
            ;;
        clean-filter)
            run_clean_filter_regression
            ;;
        colon-path)
            run_colon_path_regression
            ;;
        hash-error)
            run_hash_object_failure_regression
            ;;
        term)
            run_term_regression
            ;;
        early-term)
            run_early_term_regression
            ;;
        mkdir-collision-term)
            run_mkdir_collision_term_regression
            ;;
        git-contract)
            run_git_invocation_contract_regression
            ;;
        *)
            fail "未知聚焦测试：$1"
            ;;
    esac
    printf '工作树指纹聚焦测试通过：%s\n' "$1"
}

if [[ ! -x "$SCRIPT_UNDER_TEST" ]]; then
    fail "生产脚本不存在或不可执行：$SCRIPT_UNDER_TEST"
fi

if [[ -n ${NEBULA_FINGERPRINT_FOCUS:-} ]]; then
    run_focused_regression "$NEBULA_FINGERPRINT_FOCUS"
    exit 0
fi

init_fixture_repo "$FIXTURE" sha1
mkdir -p -- "$FIXTURE/nested"
printf '/ignored/\n' >"$FIXTURE/.gitignore"
printf 'baseline\n' >"$FIXTURE/tracked.txt"
printf 'stage baseline\n' >"$FIXTURE/staged.txt"
printf '#!/usr/bin/env bash\nprintf "mode baseline\\n"\n' >"$FIXTURE/mode.sh"
printf 'delete me\n' >"$FIXTURE/deleted.txt"
printf 'nested baseline\n' >"$FIXTURE/nested/base.txt"
ln -s -- 'target-one' "$FIXTURE/link"
git -C "$FIXTURE" add -A -- .
git -C "$FIXTURE" commit -q -m 'fixture baseline'

run_fingerprint '基线第一次调用' "$FIXTURE"
baseline=$LAST_OUTPUT
check_output_format '有 HEAD 的 SHA-1 fixture' "$baseline" sha1

run_fingerprint '基线重复调用' "$FIXTURE"
expect_equal '未变化重复运行' "$baseline" "$LAST_OUTPUT"

printf 'unstaged change\n' >"$FIXTURE/tracked.txt"
run_fingerprint 'tracked unstaged 内容变化' "$FIXTURE"
expect_different 'tracked unstaged 内容变化' "$baseline" "$LAST_OUTPUT"
unstaged=$LAST_OUTPUT

printf 'staged change\n' >"$FIXTURE/staged.txt"
git -C "$FIXTURE" add -- staged.txt
run_fingerprint 'staged 内容变化' "$FIXTURE"
expect_different 'staged 内容变化' "$unstaged" "$LAST_OUTPUT"
staged=$LAST_OUTPUT

printf 'space name\n' >"$FIXTURE/untracked with spaces.txt"
newline_name=$'untracked\nwith-newline.txt'
printf 'newline name\n' >"$FIXTURE/$newline_name"
run_fingerprint '特殊文件名 untracked 内容变化' "$FIXTURE"
expect_different '含空格和换行文件名的 untracked 内容变化' "$staged" "$LAST_OUTPUT"
untracked=$LAST_OUTPUT

chmod +x -- "$FIXTURE/mode.sh"
run_fingerprint '可执行 mode 变化' "$FIXTURE"
expect_different '可执行 mode 变化' "$untracked" "$LAST_OUTPUT"
executable=$LAST_OUTPUT

ln -snf -- 'target-two' "$FIXTURE/link"
run_fingerprint 'symlink target 变化' "$FIXTURE"
expect_different 'symlink target 变化' "$executable" "$LAST_OUTPUT"
symlink=$LAST_OUTPUT

rm -- "$FIXTURE/deleted.txt"
run_fingerprint 'tracked 删除' "$FIXTURE"
expect_different 'tracked 删除' "$symlink" "$LAST_OUTPUT"
deleted=$LAST_OUTPUT

mkdir -p -- "$FIXTURE/ignored"
printf 'ignored one\n' >"$FIXTURE/ignored/value.dat"
run_fingerprint 'ignored 文件第一次变化' "$FIXTURE"
expect_equal 'ignored 文件不影响指纹' "$deleted" "$LAST_OUTPUT"

printf 'ignored two\n' >"$FIXTURE/ignored/value.dat"
run_fingerprint 'ignored 文件第二次变化' "$FIXTURE"
expect_equal 'ignored 文件内容变化不影响指纹' "$deleted" "$LAST_OUTPUT"

run_fingerprint '从子目录调用' "$FIXTURE/nested" "$FIXTURE/ignored"
expect_equal '从子目录输出相同' "$deleted" "$LAST_OUTPUT"

UNBORN_FIXTURE="$TMP_ROOT/unborn-sha1"
init_fixture_repo "$UNBORN_FIXTURE" sha1
printf 'unborn content\n' >"$UNBORN_FIXTURE/content.txt"
ln -s -- 'unborn-target' "$UNBORN_FIXTURE/link"
run_fingerprint 'unborn SHA-1 第一次调用' "$UNBORN_FIXTURE"
unborn_sha1=$LAST_OUTPUT
check_output_format 'unborn SHA-1 fixture' "$unborn_sha1" sha1
run_fingerprint 'unborn SHA-1 重复调用' "$UNBORN_FIXTURE"
expect_equal 'unborn SHA-1 重复运行稳定' "$unborn_sha1" "$LAST_OUTPUT"

SHA256_FIXTURE="$TMP_ROOT/repository-sha256"
init_fixture_repo "$SHA256_FIXTURE" sha256
printf 'sha256 baseline\n' >"$SHA256_FIXTURE/content.txt"
git -C "$SHA256_FIXTURE" add -- content.txt
git -C "$SHA256_FIXTURE" commit -q -m 'SHA-256 fixture baseline'
run_fingerprint 'SHA-256 第一次调用' "$SHA256_FIXTURE"
sha256_first=$LAST_OUTPUT
check_output_format 'SHA-256 fixture' "$sha256_first" sha256
run_fingerprint 'SHA-256 重复调用' "$SHA256_FIXTURE"
expect_equal 'SHA-256 重复运行稳定' "$sha256_first" "$LAST_OUTPUT"

run_raw_eol_regression
run_clean_filter_regression
run_colon_path_regression
run_git_invocation_contract_regression

argument_output="$TMP_ROOT/argument-output.log"
argument_error="$TMP_ROOT/argument-error.log"
argument_state_before=$(repo_state_sha256 "$FIXTURE")
if (cd -- "$FIXTURE" && "$SCRIPT_UNDER_TEST" unexpected) \
    >"$argument_output" 2>"$argument_error"; then
    argument_status=0
else
    argument_status=$?
fi
argument_state_after=$(repo_state_sha256 "$FIXTURE")
[[ "$argument_state_after" == "$argument_state_before" ]] ||
    fail '额外参数：生产脚本修改了 fixture 状态'
check_failure_result '额外参数' "$argument_status" 1 '此命令不接受参数' \
    "$argument_output" "$argument_error"

NON_GIT_DIR="$TMP_ROOT/not-a-repository"
mkdir -- "$NON_GIT_DIR"
non_git_output="$TMP_ROOT/non-git-output.log"
non_git_error="$TMP_ROOT/non-git-error.log"
if (cd -- "$NON_GIT_DIR" && "$SCRIPT_UNDER_TEST") \
    >"$non_git_output" 2>"$non_git_error"; then
    non_git_status=0
else
    non_git_status=$?
fi
check_failure_result '非 Git 目录' "$non_git_status" 1 '当前目录不在 Git 工作树中' \
    "$non_git_output" "$non_git_error"

run_hash_object_failure_regression
run_term_regression
run_early_term_regression
run_mkdir_collision_term_regression

printf '工作树指纹测试通过：%d/%d 项（%d 次成功调用均保持真实 index、objects、worktree 与 status 不变；%d 个错误/清理场景）\n' \
    "$TEST_PASSED" "$TEST_TOTAL" "$INVOCATION_INDEX" "$ERROR_SCENARIOS"
