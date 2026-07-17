#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
REPO_ROOT=$(realpath -- "$SCRIPT_DIR/../..")
PROMPT_LIBRARY="$REPO_ROOT/docs/MILESTONE_PROMPTS.md"
LEARNING_GUIDE="$REPO_ROOT/docs/AI_LEARNING_GUIDE.md"
README="$REPO_ROOT/README.md"

create_tmp_root() {
    local raw
    local resolved

    if ! raw=$(mktemp -d 2>/dev/null); then
        if ! raw=$(TMPDIR=/tmp mktemp -d 2>/dev/null); then
            printf '里程碑提示词契约测试失败：无法创建临时目录。\n' >&2
            return 1
        fi
    fi
    if ! resolved=$(realpath -- "$raw"); then
        rm -rf -- "$raw"
        printf '里程碑提示词契约测试失败：无法解析临时目录。\n' >&2
        return 1
    fi

    case "$resolved" in
        "$REPO_ROOT"|"$REPO_ROOT"/*)
            rm -rf -- "$resolved"
            if ! raw=$(TMPDIR=/tmp mktemp -d 2>/dev/null); then
                printf '里程碑提示词契约测试失败：TMPDIR 位于仓库内，且无法在 /tmp 创建隔离目录。\n' >&2
                return 1
            fi
            if ! resolved=$(realpath -- "$raw"); then
                rm -rf -- "$raw"
                printf '里程碑提示词契约测试失败：无法解析 /tmp 中的隔离目录。\n' >&2
                return 1
            fi
            ;;
    esac

    case "$resolved" in
        "$REPO_ROOT"|"$REPO_ROOT"/*)
            rm -rf -- "$resolved"
            printf '里程碑提示词契约测试失败：临时目录不能位于仓库内。\n' >&2
            return 1
            ;;
    esac

    printf '%s\n' "$resolved"
}

if ! TMP_ROOT=$(create_tmp_root); then
    exit 1
fi

cleanup() {
    rm -rf -- "$TMP_ROOT"
}
trap cleanup EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM

fail() {
    printf '里程碑提示词契约测试失败：%s\n' "$1" >&2
    exit 1
}

HEADINGS=(
    ''
    '### M1：公共 DB API 与内存参考模型'
    '### M2：Codec、Internal Key 与 WriteBatch'
    '### M3：分段 WAL 与崩溃恢复'
    '### M4：MemTable 与完整写入路径'
    '### M5：SSTable Data Block'
    '### M6：SSTable Builder、Reader 与 Iterator'
    '### M7：Manifest 与 VersionSet'
    '### M8：Flush、多源读取与 Merge Iterator'
    '### M9：Bloom Filter 与 Block Cache'
    '### M10：Snapshot、MVCC 与 User Iterator'
    '### M11：Snapshot-aware Leveled Compaction'
    '### M12：Snapshot Isolation 事务'
    '### M13：Rust gRPC Server'
    '### M14：Go SDK 与 CLI'
    '### M15：Metrics、Tracing 与 Benchmark'
    '### M16：故障注入与正确性加固'
    '### M17：单机格式冻结与 v0.1 发布'
    '### M18：Raft 边界与库选型'
    '### M19：Raft 持久状态、选举与传输'
    '### M20：Raft 日志复制与状态机 Apply'
    '### M21：线性一致读与请求去重'
    '### M22：Raft Snapshot 与日志压缩'
    '### M23：成员变更与 Leader Transfer'
    '### M24：分布式故障验证'
    '### M25：分布式发布与恢复 Runbook'
)

DEPENDENCIES=(
    ''
    'M0'
    'M1'
    'M2'
    'M3'
    'M2'
    'M5'
    'M3/M6'
    'M4/M6/M7'
    'M6/M8'
    'M8'
    'M7-M10'
    'M10/M11'
    'M12'
    'M13'
    'M13/M14'
    'M12-M15'
    'M16'
    'M17'
    'M18'
    'M19'
    'M20'
    'M20/M21'
    'M22'
    'M23'
    'M24'
)

TUTORIALS=(
    ''
    'docs/tutorial/01-memory-db-api.md'
    'docs/tutorial/02-codec-internal-key-write-batch.md'
    'docs/tutorial/03-wal-recovery.md'
    'docs/tutorial/04-memtable-write-path.md'
    'docs/tutorial/05-sstable-data-block.md'
    'docs/tutorial/06-sstable-reader-iterator.md'
    'docs/tutorial/07-manifest-version-set.md'
    'docs/tutorial/08-flush-merge-iterator.md'
    'docs/tutorial/09-bloom-filter-block-cache.md'
    'docs/tutorial/10-snapshot-mvcc-iterator.md'
    'docs/tutorial/11-snapshot-aware-compaction.md'
    'docs/tutorial/12-snapshot-isolation-transactions.md'
    'docs/tutorial/13-rust-grpc-server.md'
    'docs/tutorial/14-go-sdk-cli.md'
    'docs/tutorial/15-observability-benchmarks.md'
    'docs/tutorial/16-fault-injection-correctness.md'
    'docs/tutorial/17-single-node-release.md'
    'docs/tutorial/18-raft-boundaries-selection.md'
    'docs/tutorial/19-raft-election-transport.md'
    'docs/tutorial/20-raft-replication-apply.md'
    'docs/tutorial/21-linearizable-read-dedup.md'
    'docs/tutorial/22-raft-snapshot-log-compaction.md'
    'docs/tutorial/23-membership-leader-transfer.md'
    'docs/tutorial/24-distributed-fault-validation.md'
    'docs/tutorial/25-distributed-release-runbook.md'
)

TOPICS=(
    ''
    '内存参考模型'
    'Internal Key'
    'Torn Write'
    '单 Writer'
    'Restart Point'
    'Arc<SsTable>'
    'CURRENT'
    'FIFO Flush'
    'False Negative'
    'Snapshot Registry'
    'Tombstone GC'
    'Write Skew'
    '慢消费者'
    'Goroutine 泄漏'
    'P99'
    'Model-Based Testing'
    '兼容 Fixture'
    '确定性 Harness'
    'HardState'
    'applied_index'
    'ReadIndex'
    '分块传输'
    'Joint Consensus'
    '永久分叉'
    '生产成熟度边界'
)

COMMON_LITERALS=(
    '请优先使用中文'
    'docs/PROJECT_STATE.md'
    'docs/roadmap.md'
    'docs/AI_LEARNING_GUIDE.md'
    'git status --short --untracked-files=all'
    'scripts/worktree-fingerprint.sh'
    '已确认任务卡'
    '任务卡 ID/版本、Base SHA、开发分支、目标分支、Draft PR 状态、批准基线完整工作树指纹、批准时间与时区、用户确认记录和失效规则'
    '工作目录、副作用、网络、超时、隔离与清理'
    '仓库外检查点'
    '首个 Red 前必须匹配批准基线；后续小节只要求证据链可追溯到批准基线'
    '批准范围内的正常实现变化不自动使任务卡失效'
    '若恢复活跃任务，交接证据必须有效；全新任务的交接包门禁记为不适用'
    '不是 `main`'
    '我亲手编写'
    '在我提交当前小节代码前，不要给出该小节的完整测试或实现'
    '只有当前小节通过 Review 后'
    'P0/P1'
    'P2'
    'P3'
    '逐字授权'
    '不得进入下一个里程碑'
)

LEARNER_FIRST_LITERALS=(
    '我亲手编写'
    '在我提交当前小节代码前，不要给出该小节的完整测试或实现'
)

REVERSED_ROLE_LITERALS=(
    '你亲手编写'
    '在你提交当前小节代码前，我不会给出该小节的完整测试或实现'
)

M1_ORCHESTRATION_CONTRACT='M1 专用提示词统一编排第 2 至第 5 轮，只能复用同一任务卡、开发分支和证据链；第 5 轮完成后生成独立验收交接包并停止；第 6 轮必须交给全新、未参与前序工作的独立验收会话；不得并行启动第二条流程。'
FINAL_ACCEPTANCE_CONTRACT='通用最终验收提示词只能在全新、未参与当前里程碑规划、实现或总 Review 的独立 AI 会话中执行；若当前会话参与过任一前序阶段，必须报告 Blocked 并停止。'
FINAL_HEADING='## 4. 通用后续提示词'
VALIDATION_ERROR=

extract_prompt() {
    local source=$1
    local start_heading=$2
    local end_heading=$3
    local destination=$4

    awk -v start="$start_heading" -v end="$end_heading" '
        $0 == start {
            found_start++
            in_section = 1
            next
        }
        in_section && $0 == end {
            found_end = 1
            in_section = 0
            exit
        }
        in_section && $0 == "```text" {
            fence_count++
            if (fence_count == 1) {
                in_prompt = 1
            }
            next
        }
        in_prompt && $0 == "```" {
            in_prompt = 0
            closed = 1
            next
        }
        in_prompt {
            print
        }
        END {
            if (found_start != 1 || !found_end || fence_count != 1 || !closed || in_prompt) {
                exit 1
            }
        }
    ' "$source" >"$destination"
}

count_literal_occurrences() {
    local source=$1
    local literal=$2

    awk -v literal="$literal" '
        {
            remainder = $0
            while ((position = index(remainder, literal)) != 0) {
                count++
                remainder = substr(remainder, position + length(literal))
            }
        }
        END { print count + 0 }
    ' "$source"
}

validate_library() {
    local source=$1
    local milestone
    local heading
    local end_heading
    local heading_count
    local prompt
    local literal
    local literal_count

    VALIDATION_ERROR=
    if [[ ! -f "$source" ]]; then
        VALIDATION_ERROR='docs/MILESTONE_PROMPTS.md 不存在'
        return 1
    fi

    for milestone in {1..25}; do
        heading=${HEADINGS[$milestone]}
        if ! heading_count=$(awk -v expected="$heading" '
                $0 == expected { count++ }
                END { print count + 0 }
            ' "$source"); then
            VALIDATION_ERROR="M$milestone 标题计数失败"
            return 1
        fi
        if [[ "$heading_count" -ne 1 ]]; then
            VALIDATION_ERROR="标题“$heading”出现 $heading_count 次，应恰好出现 1 次"
            return 1
        fi

        if [[ "$milestone" -lt 25 ]]; then
            end_heading=${HEADINGS[$((milestone + 1))]}
        else
            end_heading=$FINAL_HEADING
        fi
        prompt="$TMP_ROOT/prompt-M$milestone.txt"
        if ! extract_prompt "$source" "$heading" "$end_heading" "$prompt"; then
            VALIDATION_ERROR="M$milestone 到下一标题之间必须恰好有一个闭合的 text fence"
            return 1
        fi

        for literal in \
            "当前里程碑：M$milestone。" \
            "前置依赖：${DEPENDENCIES[$milestone]}" \
            "${TUTORIALS[$milestone]}" \
            "${TOPICS[$milestone]}" \
            "${COMMON_LITERALS[@]}"; do
            if ! grep -Fq -- "$literal" "$prompt"; then
                VALIDATION_ERROR="M$milestone 的 text fence 缺少“$literal”"
                return 1
            fi
        done

        for literal in "${LEARNER_FIRST_LITERALS[@]}"; do
            if ! literal_count=$(count_literal_occurrences "$prompt" "$literal"); then
                VALIDATION_ERROR="M$milestone 的角色字面量计数失败"
                return 1
            fi
            if [[ "$literal_count" -ne 1 ]]; then
                VALIDATION_ERROR="M$milestone 的 text fence 中“$literal”出现 $literal_count 次，应恰好出现 1 次"
                return 1
            fi
        done

        for literal in "${REVERSED_ROLE_LITERALS[@]}"; do
            if ! literal_count=$(count_literal_occurrences "$prompt" "$literal"); then
                VALIDATION_ERROR="M$milestone 的反转角色字面量计数失败"
                return 1
            fi
            if [[ "$literal_count" -ne 0 ]]; then
                VALIDATION_ERROR="M$milestone 的 text fence 禁止出现反转角色字面量“$literal”"
                return 1
            fi
        done
    done

    for literal in \
        'PROJECT_STATE 明确允许准备 M1' \
        '根据当前状态只执行下一合法阶段'; do
        if ! grep -Fq -- "$literal" "$TMP_ROOT/prompt-M1.txt"; then
            VALIDATION_ERROR="M1 的 text fence 缺少唯一编排契约“$literal”"
            return 1
        fi
    done

    if ! literal_count=$(count_literal_occurrences \
            "$TMP_ROOT/prompt-M1.txt" "$M1_ORCHESTRATION_CONTRACT"); then
        VALIDATION_ERROR='M1 唯一编排契约计数失败'
        return 1
    fi
    if [[ "$literal_count" -ne 1 ]]; then
        VALIDATION_ERROR="M1 唯一编排契约出现 $literal_count 次，应恰好出现 1 次"
        return 1
    fi

    for literal in \
        'M1 专用提示词等价承载第 2 至第 6 轮' \
        'M1 专用提示词编排第 2 至第 6 轮' \
        'M1 专用提示词统一编排第 2 至第 6 轮' \
        '根据当前状态只执行第 2 至第 6 轮中的下一合法阶段'; do
        if grep -Fq -- "$literal" "$TMP_ROOT/prompt-M1.txt"; then
            VALIDATION_ERROR="M1 的 text fence 仍含旧编排契约“$literal”"
            return 1
        fi
    done
}

validate_entry_documents() {
    local literal
    local literal_count
    local source

    for source in "$README" "$LEARNING_GUIDE"; do
        if [[ ! -f "$source" ]]; then
            fail "入口文档不存在：${source#"$REPO_ROOT/"}"
        fi
        if ! literal_count=$(count_literal_occurrences \
                "$source" "$M1_ORCHESTRATION_CONTRACT"); then
            fail "${source#"$REPO_ROOT/"} 的 M1 唯一编排契约计数失败"
        fi
        if [[ "$literal_count" -ne 1 ]]; then
            fail "${source#"$REPO_ROOT/"} 的 M1 唯一编排契约出现 $literal_count 次，应恰好出现 1 次"
        fi
        for literal in \
            'M1 专用提示词编排第 2 至第 6 轮' \
            'M1 专用启动提示词复制到全新会话，由它等价编排第 2 至第 6 轮' \
            'M1 专用提示词来承载第 2 至第 6 轮'; do
            if grep -Fq -- "$literal" "$source"; then
                fail "${source#"$REPO_ROOT/"} 仍含旧编排契约“$literal”"
            fi
        done
    done

    if ! grep -Fq -- \
        '可二选一使用 M1 专用提示词或直接逐轮使用第 2 至第 5 轮提示词。' \
        "$README"; then
        fail 'README.md 缺少 M1 两种互斥入口的连续契约'
    fi
    if ! grep -Fq -- \
        '此后只能二选一：使用 M1 专用提示词，或者直接逐轮使用第 7 节的第 2 至第 5 轮提示词。' \
        "$LEARNING_GUIDE"; then
        fail 'docs/AI_LEARNING_GUIDE.md 缺少 M1 两种互斥入口的连续契约'
    fi
    if ! grep -Fq -- \
        '随后在全新会话复制第 7 节第 6 轮提示词并提供完整交接包。' \
        "$LEARNING_GUIDE"; then
        fail 'docs/AI_LEARNING_GUIDE.md 缺少第 6 轮新会话操作说明'
    fi
}

validate_final_acceptance_contract() {
    local prompt="$TMP_ROOT/final-acceptance-prompt.txt"
    local literal_count

    if ! awk '
        $0 == "### 4.6：最终验收与交接" {
            found_start++
            in_section = 1
            next
        }
        in_section && $0 == "```text" {
            fence_count++
            if (fence_count == 1) {
                in_prompt = 1
            }
            next
        }
        in_prompt && $0 == "```" {
            in_prompt = 0
            closed = 1
            next
        }
        in_prompt { print }
        END {
            if (found_start != 1 || fence_count != 1 || !closed || in_prompt) {
                exit 1
            }
        }
    ' "$PROMPT_LIBRARY" >"$prompt"; then
        fail '通用最终验收提示词必须有唯一且闭合的 text fence'
    fi

    if ! literal_count=$(count_literal_occurrences \
            "$prompt" "$FINAL_ACCEPTANCE_CONTRACT"); then
        fail '通用最终验收独立会话契约计数失败'
    fi
    if [[ "$literal_count" -ne 1 ]]; then
        fail "通用最终验收独立会话契约出现 $literal_count 次，应恰好出现 1 次"
    fi
}

make_m1_identity_negative() {
    local destination=$1
    local literal='当前里程碑：M1。'

    awk -v start="${HEADINGS[1]}" -v end="${HEADINGS[2]}" -v literal="$literal" '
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
                in_section = 0
            }
            print
        }
    ' "$PROMPT_LIBRARY" >"$destination"
}

make_m2_fence_scope_negative() {
    local destination=$1
    local literal='我亲手编写'

    awk -v start="${HEADINGS[2]}" -v end="${HEADINGS[3]}" -v literal="$literal" '
        {
            if ($0 == start) {
                in_section = 1
            }
            if (in_section && $0 == "```text" && !prompt_seen) {
                prompt_seen = 1
                in_prompt = 1
            } else if (in_prompt && $0 == "```") {
                in_prompt = 0
                print
                print literal
                next
            } else if (in_prompt) {
                while ((position = index($0, literal)) != 0) {
                    $0 = substr($0, 1, position - 1) substr($0, position + length(literal))
                }
            }
            if ($0 == end) {
                in_section = 0
            }
            print
        }
    ' "$PROMPT_LIBRARY" >"$destination"
}

make_m1_reversed_role_negative() {
    local destination=$1
    local literal='你亲手编写'

    awk -v start="${HEADINGS[1]}" -v end="${HEADINGS[2]}" -v literal="$literal" '
        {
            if ($0 == start) {
                in_section = 1
            }
            print
            if (in_section && $0 == "```text" && !inserted) {
                print literal
                inserted = 1
            }
            if ($0 == end) {
                in_section = 0
            }
        }
    ' "$PROMPT_LIBRARY" >"$destination"
}

make_m1_orchestration_negative() {
    local destination=$1
    local old='M1 专用提示词统一编排第 2 至第 5 轮'
    local replacement='M1 专用提示词统一编排第 2 至第 6 轮'

    awk -v start="${HEADINGS[1]}" -v end="${HEADINGS[2]}" \
        -v old="$old" -v replacement="$replacement" '
        {
            if ($0 == start) {
                in_section = 1
            }
            if (in_section && $0 == "```text" && !prompt_seen) {
                prompt_seen = 1
                in_prompt = 1
            } else if (in_prompt && $0 == "```") {
                in_prompt = 0
            } else if (in_prompt && !replaced && index($0, old) != 0) {
                position = index($0, old)
                $0 = substr($0, 1, position - 1) replacement substr($0, position + length(old))
                replaced = 1
            }
            if ($0 == end) {
                in_section = 0
            }
            print
        }
        END {
            if (!replaced) {
                exit 1
            }
        }
    ' "$PROMPT_LIBRARY" >"$destination"
}

make_m25_heading_negative() {
    local destination=$1

    awk -v heading="${HEADINGS[25]}" '$0 != heading { print }' \
        "$PROMPT_LIBRARY" >"$destination"
}

expect_rejection() {
    local name=$1
    local fixture=$2

    if validate_library "$fixture"; then
        fail "$name：损坏 fixture 意外通过"
    fi
}

expect_rejection_with_diagnostic() {
    local name=$1
    local fixture=$2
    local keyword=$3

    if validate_library "$fixture"; then
        fail "$name：损坏 fixture 意外通过"
    fi
    if [[ "$VALIDATION_ERROR" != *"$keyword"* ]]; then
        fail "$name：诊断“$VALIDATION_ERROR”未包含关键字“$keyword”"
    fi
}

if ! validate_library "$PROMPT_LIBRARY"; then
    fail "$VALIDATION_ERROR"
fi
validate_entry_documents
validate_final_acceptance_contract

M1_NEGATIVE="$TMP_ROOT/missing-m1-identity.md"
make_m1_identity_negative "$M1_NEGATIVE"
expect_rejection '删除 M1 身份' "$M1_NEGATIVE"

M2_NEGATIVE="$TMP_ROOT/m2-gate-outside-fence.md"
make_m2_fence_scope_negative "$M2_NEGATIVE"
expect_rejection 'M2 学习者先写门禁移出 fence' "$M2_NEGATIVE"

M1_REVERSED_ROLE_NEGATIVE="$TMP_ROOT/m1-reversed-role.md"
make_m1_reversed_role_negative "$M1_REVERSED_ROLE_NEGATIVE"
expect_rejection 'M1 插入反转角色字面量' "$M1_REVERSED_ROLE_NEGATIVE"

M1_ORCHESTRATION_NEGATIVE="$TMP_ROOT/m1-old-orchestration.md"
make_m1_orchestration_negative "$M1_ORCHESTRATION_NEGATIVE"
expect_rejection_with_diagnostic \
    'M1 编排退回同会话第 2 至第 6 轮' \
    "$M1_ORCHESTRATION_NEGATIVE" \
    'M1 唯一编排契约'

M25_NEGATIVE="$TMP_ROOT/missing-m25-heading.md"
make_m25_heading_negative "$M25_NEGATIVE"
expect_rejection '删除 M25 标题' "$M25_NEGATIVE"

printf '里程碑提示词契约测试通过：25/25 个专用提示词，5/5 个负例被拒绝。\n'
