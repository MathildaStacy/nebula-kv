#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
REPO_ROOT=$(realpath -- "$SCRIPT_DIR/..")

create_tmp_root() {
    local raw
    local resolved

    if ! raw=$(mktemp -d 2>/dev/null); then
        if ! raw=$(TMPDIR=/tmp mktemp -d 2>/dev/null); then
            printf '文档自检错误：无法创建临时目录。\n' >&2
            return 1
        fi
    fi
    if ! resolved=$(realpath -- "$raw"); then
        rm -rf -- "$raw"
        printf '文档自检错误：无法解析临时目录。\n' >&2
        return 1
    fi

    case "$resolved" in
        "$REPO_ROOT"|"$REPO_ROOT"/*)
            rm -rf -- "$resolved"
            if ! raw=$(TMPDIR=/tmp mktemp -d 2>/dev/null); then
                printf '文档自检错误：TMPDIR 位于仓库内，且无法在 /tmp 创建隔离目录。\n' >&2
                return 1
            fi
            if ! resolved=$(realpath -- "$raw"); then
                rm -rf -- "$raw"
                printf '文档自检错误：无法解析 /tmp 中的隔离目录。\n' >&2
                return 1
            fi
            ;;
    esac

    case "$resolved" in
        "$REPO_ROOT"|"$REPO_ROOT"/*)
            rm -rf -- "$resolved"
            printf '文档自检错误：临时目录不能位于仓库内。\n' >&2
            return 1
            ;;
    esac

    printf '%s\n' "$resolved"
}

if ! TMP_ROOT=$(create_tmp_root); then
    exit 1
fi
ERRORS="$TMP_ROOT/errors.log"
MARKDOWN_COUNT=0
MERMAID_COUNT=0
MIRROR_COUNT=0

cleanup() {
    rm -rf -- "$TMP_ROOT"
}
trap cleanup EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM

: >"$ERRORS"

report_error() {
    printf '文档自检错误：%s\n' "$1" >>"$ERRORS"
}

check_link_target() {
    local markdown=$1
    local line_number=$2
    local target=$3
    local display=${markdown#"$REPO_ROOT"/}
    local link_path
    local resolved

    case "$target" in
        ''|'#'*|http://*|https://*|mailto:*|'//'*)
            return
            ;;
        /*)
            return
            ;;
    esac
    if [[ "$target" =~ ^[A-Za-z][A-Za-z0-9+.-]*: ]]; then
        return
    fi

    link_path=${target%%#*}
    if [[ -z "$link_path" ]]; then
        return
    fi
    if ! resolved=$(realpath -m -- "$(dirname -- "$markdown")/$link_path"); then
        report_error "$display:$line_number：无法解析相对链接“$target”"
        return
    fi

    case "$resolved" in
        "$REPO_ROOT"|"$REPO_ROOT"/*)
            ;;
        *)
            report_error "$display:$line_number：相对链接逃出仓库“$target”"
            return
            ;;
    esac

    if [[ ! -e "$resolved" ]]; then
        report_error "$display:$line_number：相对链接目标不存在“$target”"
    fi
}

check_markdown() {
    local markdown=$1
    local display=${markdown#"$REPO_ROOT"/}
    local kind
    local line_number
    local value
    local records="$TMP_ROOT/markdown-$MARKDOWN_COUNT.records"

    if ! awk '
            BEGIN {
                separator = sprintf("%c", 28)
                in_fence = 0
                in_html_comment = 0
            }

            function strip_indent(text, count) {
                count = 0
                while (count < 3 && substr(text, count + 1, 1) == " ") {
                    count++
                }
                return substr(text, count + 1)
            }

            function inspect_fence(text, opening, stripped, character, count, rest) {
                stripped = strip_indent(text)
                character = substr(stripped, 1, 1)
                if (character != "`" && character != "~") {
                    return 0
                }

                count = 1
                while (substr(stripped, count + 1, 1) == character) {
                    count++
                }
                if (count < 3) {
                    return 0
                }

                rest = substr(stripped, count + 1)
                if (opening && character == "`" && index(rest, "`") != 0) {
                    return 0
                }

                found_character = character
                found_length = count
                found_rest = rest
                return 1
            }

            function emit(kind, line_number, value) {
                printf "%s%s%d%s%s\n", kind, separator, line_number, separator, value
            }

            function blank(count, result, offset) {
                result = ""
                for (offset = 0; offset < count; offset++) {
                    result = result " "
                }
                return result
            }

            # 屏蔽 HTML 注释、行内代码和反斜杠转义，避免把示例文本当作链接。
            function visible_markdown(text, result, cursor, character, run_length,
                                      delimiter, remaining, ending, ignored_length) {
                result = ""
                cursor = 1
                while (cursor <= length(text)) {
                    if (in_html_comment) {
                        if (substr(text, cursor, 3) == "-->") {
                            result = result "   "
                            cursor += 3
                            in_html_comment = 0
                        } else {
                            result = result " "
                            cursor++
                        }
                        continue
                    }

                    if (substr(text, cursor, 4) == "<!--") {
                        result = result "    "
                        cursor += 4
                        in_html_comment = 1
                        continue
                    }

                    character = substr(text, cursor, 1)
                    if (character == "\\") {
                        result = result " "
                        cursor++
                        if (cursor <= length(text)) {
                            result = result " "
                            cursor++
                        }
                        continue
                    }

                    if (character == "`") {
                        run_length = 1
                        while (substr(text, cursor + run_length, 1) == "`") {
                            run_length++
                        }
                        delimiter = substr(text, cursor, run_length)
                        remaining = substr(text, cursor + run_length)
                        ending = index(remaining, delimiter)
                        if (ending != 0) {
                            ignored_length = run_length + ending - 1 + run_length
                            result = result blank(ignored_length)
                            cursor += ignored_length
                            continue
                        }
                        result = result delimiter
                        cursor += run_length
                        continue
                    }

                    result = result character
                    cursor++
                }
                return result
            }

            # 当前仓库只使用非嵌套括号目标；带空格路径必须写成 <path with spaces>。
            function emit_links(text, search_from, remaining, position, prefix,
                                target_start, rest, target, ending, after, closing) {
                search_from = 1
                while (search_from <= length(text)) {
                    remaining = substr(text, search_from)
                    position = index(remaining, "](")
                    if (position == 0) {
                        return
                    }

                    prefix = substr(remaining, 1, position - 1)
                    if (index(prefix, "[") == 0) {
                        search_from += position + 1
                        continue
                    }

                    target_start = search_from + position + 1
                    rest = substr(text, target_start)
                    sub(/^[ \t]+/, "", rest)
                    if (substr(rest, 1, 1) == "<") {
                        ending = index(rest, ">")
                        if (ending <= 1) {
                            search_from = target_start
                            continue
                        }
                        target = substr(rest, 2, ending - 2)
                        after = substr(rest, ending + 1)
                        closing = index(after, ")")
                        if (closing == 0) {
                            return
                        }
                        emit("L", NR, target)
                        search_from = target_start + ending + closing
                        continue
                    }

                    ending = index(rest, ")")
                    if (ending == 0) {
                        return
                    }
                    target = substr(rest, 1, ending - 1)
                    sub(/^[ \t]+/, "", target)
                    sub(/[ \t]+$/, "", target)
                    sub(/[ \t].*$/, "", target)
                    if (target != "") {
                        emit("L", NR, target)
                    }
                    search_from = target_start + ending
                }
            }

            {
                if (in_fence) {
                    if (inspect_fence($0, 0) && found_rest ~ /^[ \t]*$/ &&
                        found_character == open_character && found_length >= open_length) {
                        if (is_mermaid && !mermaid_checked) {
                            emit("E", open_line, "Mermaid 代码块为空或只含注释")
                        }
                        in_fence = 0
                        next
                    }

                    if (is_mermaid && !mermaid_checked) {
                        mermaid_line = $0
                        sub(/^[[:space:]]+/, "", mermaid_line)
                        sub(/[[:space:]]+$/, "", mermaid_line)
                        if (mermaid_line == "" || substr(mermaid_line, 1, 2) == "%%") {
                            next
                        }

                        if (mermaid_line ~ /^(flowchart|graph)([[:space:]]|$)/ ||
                            mermaid_line ~ /^sequenceDiagram([[:space:]]|$)/ ||
                            mermaid_line ~ /^stateDiagram(-v2)?([[:space:]]|$)/) {
                            mermaid_checked = 1
                        } else {
                            emit("E", NR, "Mermaid 根声明不受支持或拼写错误：“" mermaid_line "”")
                            mermaid_checked = 1
                        }
                    }
                    next
                }

                visible = visible_markdown($0)
                if (inspect_fence(visible, 1)) {
                    open_character = found_character
                    open_length = found_length
                    open_line = NR
                    info = found_rest
                    sub(/^[[:space:]]+/, "", info)
                    sub(/[[:space:]]+$/, "", info)
                    split(info, info_parts, /[[:space:]]+/)
                    is_mermaid = (info_parts[1] == "mermaid")
                    mermaid_checked = 0
                    in_fence = 1
                    if (is_mermaid) {
                        emit("M", NR, "mermaid")
                    }
                    next
                }

                emit_links(visible)
            }

            END {
                if (in_fence) {
                    if (is_mermaid && !mermaid_checked) {
                        emit("E", open_line, "Mermaid 代码块为空或只含注释")
                    }
                    emit("E", open_line, "未闭合的 fenced code block")
                }
            }
        ' "$markdown" >"$records"; then
        report_error "$display：Markdown 解析器执行失败"
        return
    fi

    while IFS=$'\034' read -r kind line_number value; do
        case "$kind" in
            E)
                report_error "$display:$line_number：$value"
                ;;
            L)
                check_link_target "$markdown" "$line_number" "$value"
                ;;
            M)
                MERMAID_COUNT=$((MERMAID_COUNT + 1))
                ;;
        esac
    done <"$records"
}

extract_tutorial_mirror() {
    local heading=$1
    local destination=$2

    awk -v heading="$heading" '
        function strip_indent(text, count) {
            count = 0
            while (count < 3 && substr(text, count + 1, 1) == " ") {
                count++
            }
            return substr(text, count + 1)
        }

        function inspect_fence(text, opening, stripped, character, count, rest) {
            stripped = strip_indent(text)
            character = substr(stripped, 1, 1)
            if (character != "`" && character != "~") {
                return 0
            }
            count = 1
            while (substr(stripped, count + 1, 1) == character) {
                count++
            }
            if (count < 3) {
                return 0
            }
            rest = substr(stripped, count + 1)
            if (opening && character == "`" && index(rest, "`") != 0) {
                return 0
            }
            found_character = character
            found_length = count
            found_rest = rest
            return 1
        }

        $0 == heading && !found_heading {
            found_heading = 1
            waiting_for_fence = 1
            next
        }

        waiting_for_fence {
            if ($0 ~ /^[ \t]*$/) {
                next
            }
            if (!inspect_fence($0, 1)) {
                status = 20
                exit
            }
            open_character = found_character
            open_length = found_length
            waiting_for_fence = 0
            in_fence = 1
            next
        }

        in_fence {
            if (inspect_fence($0, 0) && found_rest ~ /^[ \t]*$/ &&
                found_character == open_character && found_length >= open_length) {
                in_fence = 0
                closed = 1
                exit
            }
            print
        }

        END {
            if (status != 0) {
                exit status
            }
            if (!found_heading || waiting_for_fence) {
                exit 20
            }
            if (in_fence || !closed) {
                exit 22
            }
        }
    ' "$TUTORIAL" >"$destination"
}

check_tutorial_mirrors() {
    local mirror
    local actual
    local heading
    local heading_count
    local extracted
    local extract_status
    local cmp_output
    local actual_bytes
    local mirror_bytes
    local index=0

    for mirror in "${MIRRORS[@]}"; do
        MIRROR_COUNT=$((MIRROR_COUNT + 1))
        index=$((index + 1))
        actual="$REPO_ROOT/$mirror"
        heading="### \`$mirror\`"
        heading_count=$(awk -v heading="$heading" '$0 == heading { count++ } END { print count + 0 }' "$TUTORIAL")

        if [[ "$heading_count" -ne 1 ]]; then
            report_error "docs/tutorial/00-project-bootstrap.md：镜像标题“$heading”出现 $heading_count 次，应恰好出现 1 次"
            continue
        fi
        if [[ ! -f "$actual" ]]; then
            report_error "$mirror：教程镜像对应的真实文件不存在"
            continue
        fi

        extracted="$TMP_ROOT/mirror-$index"
        if extract_tutorial_mirror "$heading" "$extracted"; then
            :
        else
            extract_status=$?
            case "$extract_status" in
                20)
                    report_error "$mirror：精确标题后缺少 fenced 镜像代码块"
                    ;;
                22)
                    report_error "$mirror：教程镜像代码块未闭合"
                    ;;
                *)
                    report_error "$mirror：教程镜像抽取失败（退出码 $extract_status）"
                    ;;
            esac
            continue
        fi

        if cmp_output=$(cmp -- "$actual" "$extracted" 2>&1); then
            continue
        fi
        actual_bytes=$(wc -c <"$actual")
        mirror_bytes=$(wc -c <"$extracted")
        report_error "$mirror：教程镜像字节漂移（真实文件 ${actual_bytes} 字节，教程 ${mirror_bytes} 字节；$cmp_output；请检查 EOF 与空白行）"
    done
}

MIRRORS=(
    '.gitattributes'
    '.gitignore'
    'rust-toolchain.toml'
    'rustfmt.toml'
    'Cargo.toml'
    'Cargo.lock'
    'crates/nebula-core/Cargo.toml'
    'crates/nebula-core/src/lib.rs'
    'crates/nebula-core/tests/scaffold.rs'
    'go/go.mod'
    'go/internal/buildinfo/buildinfo.go'
    'go/internal/buildinfo/buildinfo_test.go'
    'Makefile'
    '.github/workflows/ci.yml'
    'scripts/check-docs.sh'
    'scripts/tests/check-docs_test.sh'
    'scripts/worktree-fingerprint.sh'
    'scripts/tests/worktree-fingerprint_test.sh'
)
TUTORIAL="$REPO_ROOT/docs/tutorial/00-project-bootstrap.md"

MARKDOWN_LIST="$TMP_ROOT/markdown-files.list"
if find "$REPO_ROOT" \
    \( -path "$REPO_ROOT/.git" -o -path "$REPO_ROOT/target" -o -path "$REPO_ROOT/go/bin" \) \
    -prune -o -type f -name '*.md' -print0 | sort -z >"$MARKDOWN_LIST"; then
    while IFS= read -r -d '' markdown; do
        MARKDOWN_COUNT=$((MARKDOWN_COUNT + 1))
        check_markdown "$markdown"
    done <"$MARKDOWN_LIST"
else
    report_error '仓库 Markdown 枚举失败'
fi

check_tutorial_mirrors

if [[ -s "$ERRORS" ]]; then
    ERROR_COUNT=$(wc -l <"$ERRORS")
    cat -- "$ERRORS" >&2
    printf '文档自检失败：共发现 %d 个问题（Mermaid 仅做结构检查，未真实渲染）。\n' \
        "$ERROR_COUNT" >&2
    exit 1
fi

printf '文档自检通过：%d 个 Markdown、%d 个 Mermaid 块、%d 个教程镜像；Mermaid 仅做结构检查。\n' \
    "$MARKDOWN_COUNT" "$MERMAID_COUNT" "$MIRROR_COUNT"
