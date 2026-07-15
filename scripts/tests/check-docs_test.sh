#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
REPO_ROOT=$(realpath -- "$SCRIPT_DIR/../..")

create_tmp_root() {
    local raw
    local resolved

    if ! raw=$(mktemp -d 2>/dev/null); then
        if ! raw=$(TMPDIR=/tmp mktemp -d 2>/dev/null); then
            printf '文档自检测试失败：无法创建临时目录。\n' >&2
            return 1
        fi
    fi
    if ! resolved=$(realpath -- "$raw"); then
        rm -rf -- "$raw"
        printf '文档自检测试失败：无法解析临时目录。\n' >&2
        return 1
    fi

    case "$resolved" in
        "$REPO_ROOT"|"$REPO_ROOT"/*)
            rm -rf -- "$resolved"
            if ! raw=$(TMPDIR=/tmp mktemp -d 2>/dev/null); then
                printf '文档自检测试失败：TMPDIR 位于仓库内，且无法在 /tmp 创建隔离目录。\n' >&2
                return 1
            fi
            if ! resolved=$(realpath -- "$raw"); then
                rm -rf -- "$raw"
                printf '文档自检测试失败：无法解析 /tmp 中的隔离目录。\n' >&2
                return 1
            fi
            ;;
    esac

    case "$resolved" in
        "$REPO_ROOT"|"$REPO_ROOT"/*)
            rm -rf -- "$resolved"
            printf '文档自检测试失败：临时目录不能位于仓库内。\n' >&2
            return 1
            ;;
    esac

    printf '%s\n' "$resolved"
}

if ! TMP_ROOT=$(create_tmp_root); then
    exit 1
fi
TEST_TOTAL=0
TEST_PASSED=0
SUCCESS_SCENARIOS=0
FIXTURE_INDEX=0
FIXTURE_DIR=
GUIDE_CONTRACTS=0
GUIDE_SCOPE_SCENARIOS=0
GUIDE="$REPO_ROOT/docs/AI_LEARNING_GUIDE.md"
CI_SECURITY_CONTRACTS=0
CI_WORKFLOW="$REPO_ROOT/.github/workflows/ci.yml"

cleanup() {
    rm -rf -- "$TMP_ROOT"
}
trap cleanup EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM

fail() {
    printf '文档自检测试失败：%s\n' "$1" >&2
    exit 1
}

extract_guide_section() {
    local guide=$1
    local start_heading=$2
    local end_heading=$3
    local destination=$4

    if ! awk -v start="$start_heading" -v end="$end_heading" '
            $0 == start {
                found_start = 1
                in_section = 1
                next
            }
            in_section && $0 == end {
                found_end = 1
                exit
            }
            in_section {
                print
            }
            END {
                if (!found_start || !found_end) {
                    exit 1
                }
            }
        ' "$guide" >"$destination"; then
        return 1
    fi
}

guide_section_contains() {
    local guide=$1
    local start_heading=$2
    local end_heading=$3
    local literal=$4
    local raw="$TMP_ROOT/guide-section-$TEST_TOTAL.raw"
    local visible="$TMP_ROOT/guide-section-$TEST_TOTAL.visible"

    if ! extract_guide_section "$guide" "$start_heading" "$end_heading" "$raw"; then
        return 1
    fi
    awk '
        /^```/ || /^~~~/ {
            in_fence = !in_fence
            next
        }
        in_fence {
            next
        }
        {
            line = $0
            output = ""
            while (length(line) != 0) {
                if (in_comment) {
                    ending = index(line, "-->")
                    if (ending == 0) {
                        line = ""
                        break
                    }
                    line = substr(line, ending + 3)
                    in_comment = 0
                    continue
                }
                opening = index(line, "<!--")
                if (opening == 0) {
                    output = output line
                    break
                }
                output = output substr(line, 1, opening - 1)
                line = substr(line, opening + 4)
                in_comment = 1
            }
            print output
        }
    ' "$raw" >"$visible"

    grep -Fq -- "$literal" "$visible"
}

guide_prompt_contains() {
    local guide=$1
    local start_heading=$2
    local end_heading=$3
    local literal=$4
    local raw="$TMP_ROOT/guide-prompt-$TEST_TOTAL.raw"
    local prompt="$TMP_ROOT/guide-prompt-$TEST_TOTAL.txt"

    if ! extract_guide_section "$guide" "$start_heading" "$end_heading" "$raw"; then
        return 1
    fi
    if ! awk '
            $0 == "```text" && !opened {
                opened = 1
                in_prompt = 1
                next
            }
            in_prompt && $0 == "```" {
                closed = 1
                exit
            }
            in_prompt {
                print
            }
            END {
                if (!opened || !closed) {
                    exit 1
                }
            }
        ' "$raw" >"$prompt"; then
        return 1
    fi

    grep -Fq -- "$literal" "$prompt"
}

require_guide_contract() {
    local name=$1
    local start_heading=$2
    local end_heading=$3
    local literal=$4

    TEST_TOTAL=$((TEST_TOTAL + 1))
    GUIDE_CONTRACTS=$((GUIDE_CONTRACTS + 1))
    if guide_section_contains "$GUIDE" "$start_heading" "$end_heading" "$literal"; then
        TEST_PASSED=$((TEST_PASSED + 1))
        return
    fi

    fail "$name：学习指南章节“$start_heading”缺少门禁文本“$literal”"
}

require_guide_prompt_contract() {
    local name=$1
    local start_heading=$2
    local end_heading=$3
    local literal=$4

    TEST_TOTAL=$((TEST_TOTAL + 1))
    GUIDE_CONTRACTS=$((GUIDE_CONTRACTS + 1))
    if guide_prompt_contains "$GUIDE" "$start_heading" "$end_heading" "$literal"; then
        TEST_PASSED=$((TEST_PASSED + 1))
        return
    fi

    fail "$name：提示词“$start_heading”缺少门禁文本“$literal”"
}

expect_guide_scope_rejection() {
    local name=$1
    local start_heading=$2
    local end_heading=$3
    local literal=$4
    local fixture="$TMP_ROOT/guide-scope-negative-$TEST_TOTAL.md"

    awk -v start="$start_heading" -v end="$end_heading" -v literal="$literal" '
        $0 == start {
            in_section = 1
        }
        $0 == end {
            print "<!-- " literal " -->"
            print "```text"
            print literal
            print "```"
            in_section = 0
        }
        in_section {
            while ((position = index($0, literal)) != 0) {
                $0 = substr($0, 1, position - 1) substr($0, position + length(literal))
            }
        }
        {
            print
        }
    ' "$GUIDE" >"$fixture"

    TEST_TOTAL=$((TEST_TOTAL + 1))
    GUIDE_SCOPE_SCENARIOS=$((GUIDE_SCOPE_SCENARIOS + 1))
    if guide_section_contains "$fixture" "$start_heading" "$end_heading" "$literal"; then
        fail "$name：门禁文本只留在同章节注释/无关 fence 后仍被接受"
    fi
    TEST_PASSED=$((TEST_PASSED + 1))
}

expect_guide_prompt_scope_rejection() {
    local name=$1
    local start_heading=$2
    local end_heading=$3
    local literal=$4
    local fixture="$TMP_ROOT/guide-prompt-negative-$TEST_TOTAL.md"

    awk -v start="$start_heading" -v end="$end_heading" -v literal="$literal" '
        {
            if ($0 == start) {
                in_section = 1
            }
            if (in_section && $0 == "```text" && !prompt_seen) {
                prompt_seen = 1
                in_prompt = 1
            } else if (in_prompt && $0 == "```") {
                in_prompt = 0
            } else if (in_prompt) {
                while ((position = index($0, literal)) != 0) {
                    $0 = substr($0, 1, position - 1) substr($0, position + length(literal))
                }
            }
            if ($0 == end) {
                print ""
                print literal
                in_section = 0
            }
            print
        }
    ' "$GUIDE" >"$fixture"

    TEST_TOTAL=$((TEST_TOTAL + 1))
    GUIDE_SCOPE_SCENARIOS=$((GUIDE_SCOPE_SCENARIOS + 1))
    if guide_prompt_contains "$fixture" "$start_heading" "$end_heading" "$literal"; then
        fail "$name：门禁文本移到提示词 fence 外后仍被接受"
    fi
    TEST_PASSED=$((TEST_PASSED + 1))
}

ci_checkout_is_hardened() {
    local workflow=$1

    awk '
        function leading_spaces(text, copy) {
            copy = text
            sub(/[^ ].*$/, "", copy)
            return length(copy)
        }
        function close_step() {
            if (step_has_checkout && !step_hardened) {
                invalid = 1
            }
            if (step_has_checkout) {
                checkout_count++
            }
            in_step = 0
            step_has_checkout = 0
            step_hardened = 0
            in_with = 0
            with_indent = -1
        }
        /^[ ]*steps:[ ]*$/ {
            in_steps = 1
            steps_indent = leading_spaces($0)
            step_indent = -1
            next
        }
        in_steps {
            indent = leading_spaces($0)
            if ($0 !~ /^[ ]*$/ && indent <= steps_indent) {
                close_step()
                in_steps = 0
                step_indent = -1
            }
        }
        in_steps && /^[ ]*-[[:space:]]+/ {
            indent = leading_spaces($0)
            if (step_indent == -1) {
                step_indent = indent
            }
            if (indent == step_indent) {
                close_step()
                in_step = 1
            }
        }
        in_step {
            indent = leading_spaces($0)
            if (in_with && $0 !~ /^[ ]*$/ && indent <= with_indent) {
                in_with = 0
                with_indent = -1
            }
        }
        in_step && /^[[:space:]]*(-[[:space:]]+)?uses:[[:space:]]*actions\/checkout@/ {
            step_has_checkout = 1
        }
        in_step && /^[[:space:]]*with:[[:space:]]*$/ {
            candidate_with_indent = leading_spaces($0)
            if (candidate_with_indent == step_indent + 2) {
                in_with = 1
                with_indent = candidate_with_indent
            } else {
                in_with = 0
                with_indent = -1
            }
        }
        in_step && in_with && /^[[:space:]]*persist-credentials:[[:space:]]*false[[:space:]]*$/ && \
            leading_spaces($0) == with_indent + 2 {
            step_hardened = 1
        }
        END {
            close_step()
            if (checkout_count == 0 || invalid) {
                exit 1
            }
        }
    ' "$workflow"
}

require_ci_security_contract() {
    local name=$1

    TEST_TOTAL=$((TEST_TOTAL + 1))
    CI_SECURITY_CONTRACTS=$((CI_SECURITY_CONTRACTS + 1))
    if ci_checkout_is_hardened "$CI_WORKFLOW"; then
        TEST_PASSED=$((TEST_PASSED + 1))
        return
    fi

    fail "$name：checkout step 缺少 persist-credentials: false"
}

expect_ci_scope_rejection() {
    local name=$1
    local fixture="$TMP_ROOT/ci-scope-negative.yml"
    local boundary_fixture="$TMP_ROOT/ci-step-boundary-negative.yml"
    local env_fixture="$TMP_ROOT/ci-env-negative.yml"
    local scalar_fixture="$TMP_ROOT/ci-block-scalar-negative.yml"

    awk '
        /^[[:space:]]*persist-credentials:[[:space:]]*false[[:space:]]*$/ {
            next
        }
        {
            print
        }
        END {
            print ""
            print "      - name: 检出代码"
            print "        run: echo unrelated"
            print "        # persist-credentials: false 只出现在无关位置"
        }
    ' "$CI_WORKFLOW" >"$fixture"

    TEST_TOTAL=$((TEST_TOTAL + 1))
    CI_SECURITY_CONTRACTS=$((CI_SECURITY_CONTRACTS + 1))
    if ci_checkout_is_hardened "$fixture"; then
        fail "$name：配置移到 checkout step 外后仍被接受"
    fi
    printf '%s\n' \
        'jobs:' \
        '  check:' \
        '    steps:' \
        '      - uses: actions/checkout@example' \
        '      - uses: actions/setup-go@example' \
        '        with:' \
        '          persist-credentials: false' >"$boundary_fixture"
    if ci_checkout_is_hardened "$boundary_fixture"; then
        fail "$name：无 name 的下一 step 被错误归入 checkout"
    fi
    printf '%s\n' \
        'jobs:' \
        '  check:' \
        '    steps:' \
        '      - uses: actions/checkout@example' \
        '        env:' \
        '          persist-credentials: false' >"$env_fixture"
    if ci_checkout_is_hardened "$env_fixture"; then
        fail "$name：with 之外的同名键被错误当作 action input"
    fi
    printf '%s\n' \
        'jobs:' \
        '  check:' \
        '    steps:' \
        '      - uses: actions/checkout@example' \
        '        env:' \
        '          NOTE: |' \
        '            with:' \
        '              persist-credentials: false' >"$scalar_fixture"
    if ci_checkout_is_hardened "$scalar_fixture"; then
        fail "$name：block scalar 内容被错误当作 action input"
    fi
    TEST_PASSED=$((TEST_PASSED + 1))
}

make_fixture() {
    FIXTURE_INDEX=$((FIXTURE_INDEX + 1))
    FIXTURE_DIR="$TMP_ROOT/fixture-$FIXTURE_INDEX"
    mkdir -p -- "$FIXTURE_DIR"

    tar \
        --exclude='./.git' \
        --exclude='./target' \
        --exclude='./go/bin' \
        --exclude='./go/coverage.out' \
        --exclude='*.prof' \
        --exclude='*.tmp' \
        -C "$REPO_ROOT" -cf - . | tar -C "$FIXTURE_DIR" -xf -
}

expect_success() {
    local name=$1
    local output="$TMP_ROOT/output-$FIXTURE_INDEX.log"

    TEST_TOTAL=$((TEST_TOTAL + 1))
    if (cd -- "$TMP_ROOT" && bash -- "$FIXTURE_DIR/scripts/check-docs.sh") >"$output" 2>&1; then
        TEST_PASSED=$((TEST_PASSED + 1))
        SUCCESS_SCENARIOS=$((SUCCESS_SCENARIOS + 1))
        return
    fi

    sed -n '1,120p' -- "$output" >&2
    fail "$name：干净 fixture 应通过"
}

expect_failure() {
    local name=$1
    local keyword=$2
    local output="$TMP_ROOT/output-$FIXTURE_INDEX.log"

    TEST_TOTAL=$((TEST_TOTAL + 1))
    if (cd -- "$TMP_ROOT" && bash -- "$FIXTURE_DIR/scripts/check-docs.sh") >"$output" 2>&1; then
        fail "$name：损坏 fixture 意外通过"
    fi
    if ! grep -Fq -- "$keyword" "$output"; then
        sed -n '1,120p' -- "$output" >&2
        fail "$name：诊断未包含关键字“$keyword”"
    fi

    TEST_PASSED=$((TEST_PASSED + 1))
}

require_guide_prompt_contract \
    'Public CI 与候选提交绑定' \
    '### 第 1 轮：M0 只读独立验收' \
    '### 第 2 轮：M1 前置诊断，一次一问' \
    'Public `main` 最新完成的规定 workflow run 必须满足 status=completed、conclusion=success 且 head SHA 等于候选 Commit'
require_guide_contract \
    'M0 学习验收需要答题证据' \
    '### 5.5 两条独立验收线' \
    '### 5.6 模板选择表' \
    '没有可审计答题记录时，M0 学习验收只能是 Blocked'
require_guide_prompt_contract \
    '跨会话交接包可校验' \
    '### 6.8 上下文交接与授权状态同步' \
    '### 6.9 下一里程碑门禁' \
    '交接包路径与 SHA-256'
require_guide_contract \
    '完整枚举未跟踪文件' \
    '### 2.1 固定阅读顺序' \
    '### 2.2 可直接复制的恢复提示词' \
    '`git status --short --untracked-files=all` 与 `git ls-files --others --exclude-standard`'
require_guide_contract \
    'M1 独立分支与 PR 门禁' \
    '### 5.1 里程碑任务卡模板' \
    '### 5.2 写前用户改动检查点' \
    'M1 起必须使用独立分支和 Pull Request；里程碑验收与用户确认前禁止合并'
require_guide_prompt_contract \
    'M1 教程同步门禁' \
    '### 第 5 轮：全部小任务完成后的 M1 总 Review' \
    '### 第 6 轮：M1 独立验收并等待用户确认' \
    'M1 教程必须与实现、测试和 PROJECT_STATE 同步'
require_guide_prompt_contract \
    '状态同步与 Git 写入授权分离' \
    '### 6.8 上下文交接与授权状态同步' \
    '### 6.9 下一里程碑门禁' \
    '状态同步授权不包含创建 Commit、推送远端或合并 Pull Request 的授权'
require_guide_prompt_contract \
    'M1 状态同步进入 Draft PR head' \
    '### 6.8 上下文交接与授权状态同步' \
    '### 6.9 下一里程碑门禁' \
    'M1 的状态同步 Commit 必须推送到任务卡开发分支并成为未合并 Draft PR 的 head'
require_guide_prompt_contract \
    '交接包原始字节可复现' \
    '### 6.8 上下文交接与授权状态同步' \
    '### 6.9 下一里程碑门禁' \
    '交接包 payload 固定为 UTF-8、LF 换行、无 BOM，并且末尾恰好一个 LF'
require_guide_prompt_contract \
    '通用规划生成 M1 分支字段' \
    '### 6.2 当前里程碑规划' \
    '### 6.3 学习者先写代码的结对模式' \
    'M1 起任务卡必须填写开发分支、目标分支和 Draft PR 创建点'
require_guide_prompt_contract \
    '学习者实现模式守住 M1 分支' \
    '### 6.3 学习者先写代码的结对模式' \
    '### 6.4 AI 受限实现' \
    'M1 起，每次写入前都必须证明当前分支等于任务卡开发分支且不是 `main`'
require_guide_prompt_contract \
    'AI 受限实现模式守住 M1 分支' \
    '### 6.4 AI 受限实现' \
    '### 6.5 系统化调试' \
    'M1 起，每次写入前都必须证明当前分支等于任务卡开发分支且不是 `main`'
require_guide_prompt_contract \
    '系统化调试守住 M1 分支' \
    '### 6.5 系统化调试' \
    '### 6.6 只读代码审查' \
    'M1 起，任何调试写入前都必须重新核对任务卡开发分支且禁止在 `main` 修复'
require_guide_prompt_contract \
    '通用 Review 绑定 PR head' \
    '### 6.6 只读代码审查' \
    '### 6.7 独立验收' \
    'M1 起，Review 包必须包含开发分支、目标分支、PR URL、状态和 head SHA'
require_guide_prompt_contract \
    '通用独立验收绑定 PR head' \
    '### 6.7 独立验收' \
    '### 6.8 上下文交接与授权状态同步' \
    'M1 起，独立验收必须绑定未合并 PR 的 head Commit'
require_guide_prompt_contract \
    'M0 首次发布无需杜撰任务卡' \
    '### 6.8 上下文交接与授权状态同步' \
    '### 6.9 下一里程碑门禁' \
    'M0 首次发布没有 5.1 任务卡时，任务卡字段记“不适用”且同步后规定验证固定为仓库根目录的 `make check`'
require_guide_prompt_contract \
    '已发布基线允许进入下一门禁' \
    '### 6.9 下一里程碑门禁' \
    '## 7. M0 到 M1 的六轮教学提示词' \
    '门禁处于已发布基线时，PR 必须已合并且 `main` 的发布 Commit 与规定 CI 匹配'
expect_guide_scope_rejection \
    '学习指南正文门禁不能藏在注释或 fence' \
    '### 5.1 里程碑任务卡模板' \
    '### 5.2 写前用户改动检查点' \
    'M1 起必须使用独立分支和 Pull Request；里程碑验收与用户确认前禁止合并'
expect_guide_prompt_scope_rejection \
    '提示词门禁必须位于生效 fence' \
    '### 6.8 上下文交接与授权状态同步' \
    '### 6.9 下一里程碑门禁' \
    '状态同步授权不包含创建 Commit、推送远端或合并 Pull Request 的授权'
require_ci_security_contract \
    'Pull Request 不持久化 checkout 凭据'
expect_ci_scope_rejection \
    'checkout 凭据配置必须位于对应 step'

make_fixture
printf '\n````text\n~~~\n```\n````\n\n普通文本 ](docs/definitely-missing.md)\n`[行内示例](docs/definitely-missing.md)`\n<!-- [禁用链接](docs/definitely-missing.md) -->\n\\[转义示例](docs/definitely-missing.md)\n' >>"$FIXTURE_DIR/README.md"
expect_success '干净仓库'

make_fixture
printf '\n[故意损坏的本地链接](docs/definitely-missing.md)\n' >>"$FIXTURE_DIR/README.md"
expect_failure '不存在的相对链接' '相对链接目标不存在'

make_fixture
printf '\n```text\n故意不闭合代码块\n' >>"$FIXTURE_DIR/README.md"
expect_failure '未闭合 fence' '未闭合'

make_fixture
printf '\n```mermaid\nflowchat LR\n    A --> B\n```\n' >>"$FIXTURE_DIR/README.md"
expect_failure '非法 Mermaid 根声明' 'Mermaid 根声明'

make_fixture
printf '\n' >>"$FIXTURE_DIR/Cargo.toml"
expect_failure '教程镜像漂移' '教程镜像字节漂移'

if [[ ${NEBULAKV_DOCS_TMPDIR_CHILD:-0} != 1 ]]; then
    make_fixture
    mkdir -p -- "$FIXTURE_DIR/-option-temp"
    output="$TMP_ROOT/output-tmpdir-isolation.log"
    TEST_TOTAL=$((TEST_TOTAL + 1))
    if (cd -- "$FIXTURE_DIR" && \
        TMPDIR=-option-temp NEBULAKV_DOCS_TMPDIR_CHILD=1 \
        bash -- scripts/tests/check-docs_test.sh) >"$output" 2>&1; then
        if ! grep -Fq -- '文档自检测试通过：26/26 项' "$output"; then
            sed -n '1,120p' -- "$output" >&2
            fail '仓库内相对 TMPDIR：子测试缺少成功汇总'
        fi
        TEST_PASSED=$((TEST_PASSED + 1))
        SUCCESS_SCENARIOS=$((SUCCESS_SCENARIOS + 1))
    else
        sed -n '1,120p' -- "$output" >&2
        fail '仓库内相对 TMPDIR：隔离回归失败'
    fi
fi

printf '文档自检测试通过：%d/%d 项（%d 个通过场景，4 个预期失败场景，%d 项学习门禁契约，%d 个章节错位拒绝场景，%d 项 CI 安全契约）\n' \
    "$TEST_PASSED" "$TEST_TOTAL" "$SUCCESS_SCENARIOS" "$GUIDE_CONTRACTS" \
    "$GUIDE_SCOPE_SCENARIOS" "$CI_SECURITY_CONTRACTS"
