# Milestone Learning Prompt Library Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 为 NebulaKV 建立 M1-M25 共 25 个可独立复制的新会话教学提示词、通用后续提示词，以及可重复执行的结构契约检查。

**Architecture:** `docs/MILESTONE_PROMPTS.md` 是提示词正文，`docs/AI_LEARNING_GUIDE.md` 是使用入口，`docs/PROJECT_STATE.md` 只记录这项 M0 学习基础设施且不推进里程碑。新增独立 Bash 契约测试读取每个里程碑章节的唯一 `text` fence，验证共同门禁、教程路径和专属技术主题；`make docs-check` 统一调用它。

**Tech Stack:** Markdown、Bash、GNU `awk`/`grep`/`realpath`/`mktemp`、GNU Make、现有文档检查与工作树指纹工具。

---

## 文件结构

- Create: `docs/MILESTONE_PROMPTS.md`：M1-M25 专用启动提示词与通用后续提示词。
- Create: `scripts/tests/milestone-prompts_test.sh`：提示词结构、共同门禁和专属主题契约测试。
- Modify: `docs/AI_LEARNING_GUIDE.md`：增加提示词库入口、渐进式教程规则和使用顺序。
- Modify: `README.md`：在学习入口链接提示词库。
- Modify: `docs/PROJECT_STATE.md`：记录提示词库和检查脚本已经实现，但保持 M0、M1 未开始。
- Modify: `Makefile`：把新契约测试接入 `docs-check`。
- Modify: `docs/tutorial/00-project-bootstrap.md`：只同步已受镜像约束的 `Makefile` 代码块，并更新文档检查说明与预期输出。
- Existing design: `docs/design/milestone-prompt-system.md`：实施范围和验收依据，不在实施时扩大设计。

不新增 ADR。提示词体系是学习工作流，不修改数据库架构、公共 API、文件格式、网络协议或持久化不变量。

## 里程碑提示词索引

实施时固定以下标题、教程主路径和最小专属主题；测试脚本逐项验证：

| 里程碑 | 精确标题 | 路线图依赖 | 教程主路径 | 最小专属主题 |
|---|---|---|---|---|
| M1 | `### M1：公共 DB API 与内存参考模型` | M0 | `docs/tutorial/01-memory-db-api.md` | 内存参考模型 |
| M2 | `### M2：Codec、Internal Key 与 WriteBatch` | M1 | `docs/tutorial/02-codec-internal-key-write-batch.md` | Internal Key |
| M3 | `### M3：分段 WAL 与崩溃恢复` | M2 | `docs/tutorial/03-wal-recovery.md` | Torn Write |
| M4 | `### M4：MemTable 与完整写入路径` | M3 | `docs/tutorial/04-memtable-write-path.md` | 单 Writer |
| M5 | `### M5：SSTable Data Block` | M2 | `docs/tutorial/05-sstable-data-block.md` | Restart Point |
| M6 | `### M6：SSTable Builder、Reader 与 Iterator` | M5 | `docs/tutorial/06-sstable-reader-iterator.md` | `Arc<SsTable>` |
| M7 | `### M7：Manifest 与 VersionSet` | M3/M6 | `docs/tutorial/07-manifest-version-set.md` | CURRENT |
| M8 | `### M8：Flush、多源读取与 Merge Iterator` | M4/M6/M7 | `docs/tutorial/08-flush-merge-iterator.md` | FIFO Flush |
| M9 | `### M9：Bloom Filter 与 Block Cache` | M6/M8 | `docs/tutorial/09-bloom-filter-block-cache.md` | False Negative |
| M10 | `### M10：Snapshot、MVCC 与 User Iterator` | M8 | `docs/tutorial/10-snapshot-mvcc-iterator.md` | Snapshot Registry |
| M11 | `### M11：Snapshot-aware Leveled Compaction` | M7-M10 | `docs/tutorial/11-snapshot-aware-compaction.md` | Tombstone GC |
| M12 | `### M12：Snapshot Isolation 事务` | M10/M11 | `docs/tutorial/12-snapshot-isolation-transactions.md` | Write Skew |
| M13 | `### M13：Rust gRPC Server` | M12 | `docs/tutorial/13-rust-grpc-server.md` | 慢消费者 |
| M14 | `### M14：Go SDK 与 CLI` | M13 | `docs/tutorial/14-go-sdk-cli.md` | Goroutine 泄漏 |
| M15 | `### M15：Metrics、Tracing 与 Benchmark` | M13/M14 | `docs/tutorial/15-observability-benchmarks.md` | P99 |
| M16 | `### M16：故障注入与正确性加固` | M12-M15 | `docs/tutorial/16-fault-injection-correctness.md` | Model-Based Testing |
| M17 | `### M17：单机格式冻结与 v0.1 发布` | M16 | `docs/tutorial/17-single-node-release.md` | 兼容 Fixture |
| M18 | `### M18：Raft 边界与库选型` | M17 | `docs/tutorial/18-raft-boundaries-selection.md` | 确定性 Harness |
| M19 | `### M19：Raft 持久状态、选举与传输` | M18 | `docs/tutorial/19-raft-election-transport.md` | HardState |
| M20 | `### M20：Raft 日志复制与状态机 Apply` | M19 | `docs/tutorial/20-raft-replication-apply.md` | `applied_index` |
| M21 | `### M21：线性一致读与请求去重` | M20 | `docs/tutorial/21-linearizable-read-dedup.md` | ReadIndex |
| M22 | `### M22：Raft Snapshot 与日志压缩` | M20/M21 | `docs/tutorial/22-raft-snapshot-log-compaction.md` | 分块传输 |
| M23 | `### M23：成员变更与 Leader Transfer` | M22 | `docs/tutorial/23-membership-leader-transfer.md` | Joint Consensus |
| M24 | `### M24：分布式故障验证` | M23 | `docs/tutorial/24-distributed-fault-validation.md` | 永久分叉 |
| M25 | `### M25：分布式发布与恢复 Runbook` | M24 | `docs/tutorial/25-distributed-release-runbook.md` | 生产成熟度边界 |

### Task 1: 建立提示词契约的 Red Test

**Files:**
- Create: `scripts/tests/milestone-prompts_test.sh`
- Modify: `Makefile`
- Modify: `docs/tutorial/00-project-bootstrap.md`

- [ ] **Step 1: 创建独立测试脚本**

测试脚本必须：

- 从脚本位置解析仓库根目录；
- 在仓库外创建并清理临时目录；
- 要求 `docs/MILESTONE_PROMPTS.md` 存在；
- 按上表验证 25 个精确标题，各标题恰好出现一次；
- 从每个标题到下一标题之间抽取唯一的第一个 `text` fence；
- 验证当前里程碑编号、路线图依赖、教程路径、专属主题和共同门禁；
- 共同门禁至少包含按顺序读取事实源和 AI 学习规范、完整任务卡身份与失效规则、命令副作用边界、仓库外检查点、非 `main` 分支、学习者先写、答案逐节解锁、真实验证、P0-P3、状态写入单独授权、禁止跨里程碑；
- 使用四个临时负例证明：删除 M1 身份、把 M2 的学习者先写门禁移到 fence 外、在保留正确学习者先写句子的 M1 fence 内插入旧反转角色字面量、删除 M25 标题时都会被拒绝；
- 成功时只输出一行：`里程碑提示词契约测试通过：25/25 个专用提示词，4/4 个负例被拒绝。`

核心抽取函数采用下面的精确状态机，不把 fence 外正文当作提示词：

```bash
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
```

每个抽取结果使用 `grep -Fq -- "$literal" "$prompt"` 检查精确字面量。依赖字段使用 `前置依赖：` 加上表中的值，例如 M8 为 `前置依赖：M4/M6/M7`。负例只写仓库外临时副本，不修改真实工作树。

所有 25 个抽取结果必须包含以下精确共同文本；测试脚本把里程碑编号、教程路径和专属主题作为另外三类逐项断言：

```text
请优先使用中文
docs/PROJECT_STATE.md
docs/roadmap.md
docs/AI_LEARNING_GUIDE.md
git status --short --untracked-files=all
scripts/worktree-fingerprint.sh
已确认任务卡
任务卡 ID/版本、Base SHA、开发分支、目标分支、Draft PR 状态、批准基线完整工作树指纹、批准时间与时区、用户确认记录和失效规则
工作目录、副作用、网络、超时、隔离与清理
仓库外检查点
首个 Red 前必须匹配批准基线；后续小节只要求证据链可追溯到批准基线
批准范围内的正常实现变化不自动使任务卡失效
若恢复活跃任务，交接证据必须有效；全新任务的交接包门禁记为不适用
不是 `main`
我亲手编写
在我提交当前小节代码前，不要给出该小节的完整测试或实现
只有当前小节通过 Review 后
P0/P1
P2
P3
逐字授权
不得进入下一个里程碑
```

其中两句学习者先写契约在每个抽取 prompt 中必须各自恰好出现一次；旧反转角色字面量 `你亲手编写` 和 `在你提交当前小节代码前，我不会给出该小节的完整测试或实现` 必须各自出现零次。测试使用固定字面量子串计数，不依赖正则或会受 `pipefail` 干扰的管道。

- [ ] **Step 2: 接入统一文档检查**

把真实 `Makefile` 和 M0 教程中 `### \`Makefile\`` 后的镜像同时改为：

```make
docs-check: scripts/check-docs.sh scripts/tests/check-docs_test.sh scripts/tests/milestone-prompts_test.sh
	./scripts/check-docs.sh
	./scripts/tests/check-docs_test.sh
	./scripts/tests/milestone-prompts_test.sh
```

- [ ] **Step 3: 设置执行权限并验证 Red**

Run:

```bash
chmod +x scripts/tests/milestone-prompts_test.sh
make docs-check
```

Expected: non-zero；现有 Markdown 与镜像检查先通过，新测试明确报告 `docs/MILESTONE_PROMPTS.md 不存在`。不得通过删掉新测试或降低 25 个里程碑数量来消除 Red。

### Task 2: 编写提示词库框架和 M1-M4

**Files:**
- Create: `docs/MILESTONE_PROMPTS.md`

- [ ] **Step 1: 写入使用契约和专用提示词章节入口**

文档固定为：

````markdown
# NebulaKV M1-M25 里程碑教学提示词

## 1. 使用方式

## 2. 状态与授权边界

## 3. 专用启动提示词

### M1：公共 DB API 与内存参考模型

```text
你现在是我的 NebulaKV 数据库内核导师和结对教练。请优先使用中文。
当前里程碑：M1。
先读取仓库事实源并核对前置门禁；门禁不成立时只报告最小下一步，不修改文件。
```
````

第 1 节说明复制对应 `text` fence 到新会话；第 2 节明确提示词是学习脚本而不是实现证据，Planned、Implemented、Verified 不得混淆。这里展示的是文件外形；Step 2 必须把 M1-M4 的全部共同契约与专属内容写入各自 fence。

- [ ] **Step 2: 完整编写 M1-M4 专用提示词**

每段必须独立包含：学习者背景、事实源读取顺序、前置门禁、精确目标与非目标、数据库原理、Rust 原理、教程渐进产出、TDD 小节循环、Review、验收、状态同步与停止门禁。

每段还必须完整要求最终教程覆盖以下 22 类内容：教程元数据；目标与非目标；前置知识；数据库原理及工业实现对照；Rust/Go 原理；替代方案；不变量与失败模型；Mermaid 图；文件清单；分节 TDD；已解锁小节的完整测试与代码；所有权与并发；错误传播；边界与防 OOM；调试；性能成本与 benchmark 记录方法；故障/属性/模糊/模型测试；P0-P3 自审；验收命令；已知限制与演进；练习与下一章预告；最终文件索引。数据库与语言原理必须用当前里程碑的具体数据结构、调用链、反例和崩溃点讲解，不能只列术语。

M1-M4 的专属边界必须分别覆盖路线图中的尺寸上限、Sequence、WAL durability 和 MemTable Freeze 规则，且明确 M1 不实现 M2 编码、M2 不写 WAL、M3 不实现 MemTable 完整写路径、M4 不实现 SSTable。M1 还必须声明：PROJECT_STATE 允许准备 M1 后，专用提示词只按状态编排第 2 至第 5 轮并复用同一任务卡、开发分支和证据链；第 5 轮后生成独立验收交接包并停止；第 6 轮必须交给全新、未参与前序工作的独立验收会话。使用者不能同时启动分轮提示词形成第二条流程。

- [ ] **Step 3: 运行局部人工检查**

Run:

```bash
rg -n '^### M[1-4]：|^```text$|当前里程碑：M[1-4]' docs/MILESTONE_PROMPTS.md
```

Expected: M1-M4 四个精确标题、四个独立 `text` fence 起点和四个里程碑身份均可见；全量测试仍因 M5-M25 尚未写入而保持 Red。

### Task 3: 编写 M5-M9 磁盘表与读取路径提示词

**Files:**
- Modify: `docs/MILESTONE_PROMPTS.md`

- [ ] **Step 1: 写入 M5-M9 五段完整提示词**

逐段覆盖 Data Block 边界解析、SSTable 生命周期、Manifest 原子切换、Flush/WAL 回收、Bloom Filter 与并发 LRU。M6 必须结合 `Arc<SsTable>` 解释 Ownership、Clone 成本、`Send/Sync` 与 Iterator 持有关系；M8 必须把安装顺序和并发 Scan/Flush 作为崩溃一致性重点。

- [ ] **Step 2: 核对阶段边界**

Run:

```bash
rg -n '^### M([5-9])：|Restart Point|Arc<SsTable>|CURRENT|FIFO Flush|False Negative' docs/MILESTONE_PROMPTS.md
```

Expected: 五个标题和五项最小专属主题均位于对应提示词；M9 不能声称 Bloom Filter 决定 Key 不存在，损坏 Filter 不能制造 False Negative。

### Task 4: 编写 M10-M17 MVCC、事务、服务、工具与单机发布提示词

**Files:**
- Modify: `docs/MILESTONE_PROMPTS.md`

- [ ] **Step 1: 写入 M10-M12**

M10 讲清 Snapshot Registry、Internal/User Iterator 与 GC 水位；M11 在任何删除旧版本或 Tombstone 前要求证明 Snapshot 和下层 Key Range 条件；M12 固定 Snapshot Isolation + first-committer-wins、五状态事务机、Write Skew 和 `OutcomeUnknown`，禁止声称 Serializable。

- [ ] **Step 2: 写入 M13-M17**

M13-M14 分别定制 Rust 异步网络边界和 Go `context`/流式 Iterator/资源释放；M15 禁止虚构 benchmark 数字；M16 覆盖 Fault、Model、Property、Fuzz、Kill 与并发矩阵；M17 只做格式冻结、兼容 Fixture、干净环境 E2E 和 `v0.1.0` 发布门禁。

- [ ] **Step 3: 核对单机阶段关键声明**

Run:

```bash
rg -n '^### M(1[0-7])：|Snapshot Registry|Tombstone GC|Write Skew|慢消费者|Goroutine 泄漏|P99|Model-Based Testing|兼容 Fixture' docs/MILESTONE_PROMPTS.md
```

Expected: M10-M17 八个标题和对应专属主题齐全；M17 明确单机发布不等于生产认证，也不进入 Raft 实现。

### Task 5: 编写 M18-M25 分布式提示词和通用后续提示词

**Files:**
- Modify: `docs/MILESTONE_PROMPTS.md`

- [ ] **Step 1: 写入 M18-M25**

M18 必须重新比较教学 Raft、自研可用版和成熟库，ADR-0011 仍是 Proposed 时不得假装选型完成。M19-M23 依次覆盖 HardState、选举、复制/Apply、ReadIndex/去重、Snapshot、Joint Consensus 与 Leader Transfer。M24 使用确定性网络和磁盘故障验证安全性；M25 输出部署与恢复 Runbook，并明确不宣称生产成熟。

- [ ] **Step 2: 写入通用后续提示词**

在 `## 4. 通用后续提示词` 下提供且仅提供以下六类完整 `text` fence：

1. 开始或继续当前小节；
2. 深入解释当前概念；
3. 检查我的 Red Test；
4. 只读 Review 当前实现；
5. 系统化调试失败；
6. 最终验收与交接。

每段都必须继承当前任务卡范围，不允许改变里程碑；Review 必须 Findings First；最终验收必须区分代码与学习结论，并停在用户门禁。

- [ ] **Step 3: 运行契约测试验证 Green**

Run:

```bash
./scripts/tests/milestone-prompts_test.sh
make docs-check
```

Expected:

```text
里程碑提示词契约测试通过：25/25 个专用提示词，4/4 个负例被拒绝。
```

`make docs-check` 返回 0；Markdown、Mermaid 和既有 27/27 文档回归检查继续通过。

- [ ] **Step 4: 提交提示词正文与契约测试**

Run:

```bash
git add -- docs/MILESTONE_PROMPTS.md scripts/tests/milestone-prompts_test.sh Makefile docs/tutorial/00-project-bootstrap.md
git commit -m "docs: add milestone learning prompts"
```

提交前确认 staged Diff 只有上列四个路径，且测试脚本 mode 为 `100755`。

### Task 6: 接入学习入口并同步 M0 事实基线

**Files:**
- Modify: `docs/AI_LEARNING_GUIDE.md`
- Modify: `README.md`
- Modify: `docs/PROJECT_STATE.md`
- Modify: `docs/MILESTONE_PROMPTS.md`
- Modify: `scripts/tests/milestone-prompts_test.sh`
- Modify: `docs/tutorial/00-project-bootstrap.md`
- Modify: `docs/plans/2026-07-17-milestone-prompt-library.md`

- [ ] **Step 1: 更新学习指南**

在事实源与通用提示词章节之间增加专用提示词库入口，明确：

- 先选当前里程碑的专用启动提示词，再使用通用后续提示词；
- 初始教程不泄露未来小节完整答案；
- 已通过小节才把完整测试、代码与解释写回教程；
- 任务卡、分支、写入授权和状态同步规则仍以本指南为准；
- M0 到 M1 的六轮流程仍是当前首次门禁，提示词库不能绕过它；
- PROJECT_STATE 允许准备 M1 后，专用提示词只编排第 2 至第 5 轮；第 5 轮后生成独立验收交接包并停止，第 6 轮必须由全新、未参与前序工作的独立验收会话执行；
- 专用入口与逐轮入口不得并行，且必须复用同一任务卡、开发分支和证据链。

先扩展 `scripts/tests/milestone-prompts_test.sh` 并取得旧 2 至 6 轮语义的预期 Red，再同步 M1 专用提示词、学习指南与 README 恢复 Green。新增负例必须把第 2 至第 5 轮篡改回第 2 至第 6 轮，并核对失败来自 M1 唯一编排契约，而不是无关解析错误。

- [ ] **Step 2: 更新 README**

在“开始学习”中链接 `docs/MILESTONE_PROMPTS.md`，说明只有 `PROJECT_STATE` 允许进入对应里程碑时才复制该提示词；M1 专用入口只编排第 2 至第 5 轮，第 6 轮必须在全新的独立验收会话中执行。

- [ ] **Step 3: 更新 PROJECT_STATE**

只做以下事实同步：

- Implemented 增加 M1-M25 专用提示词库和契约测试；
- 当前目录增加 `docs/MILESTONE_PROMPTS.md` 与 `scripts/tests/milestone-prompts_test.sh`；
- 测试说明增加提示词契约覆盖；
- 已知问题说明教程正文仍按里程碑渐进生成；
- 当前里程碑保持 M0，Gate 仍要求完成 M0 学习面试和既有授权流程，M1 尚未开始。

- [ ] **Step 4: 更新 M0 教程说明**

保留已经同步的 `Makefile` 镜像，更新文档检查说明、测试方法和预期输出，明确新增测试验证的是学习提示词结构，不是数据库功能。

- [ ] **Step 5: 验证链接、状态与范围**

Run:

```bash
make docs-check
rg -n '当前里程碑：`M0|M1 尚未开始|MILESTONE_PROMPTS' README.md docs/PROJECT_STATE.md docs/AI_LEARNING_GUIDE.md
git diff --check
```

Expected: 文档检查返回 0；三个入口均能定位提示词库；状态仍是 M0 且明确 M1 尚未开始；README、学习指南和 M1 专用提示词对第 2 至第 5 轮、独立验收交接包、新会话第 6 轮、同一任务卡/开发分支/证据链及禁止并行的说明一致；Diff 无空白错误。

- [ ] **Step 6: 提交导航和事实同步**

Run:

```bash
git add -- README.md docs/AI_LEARNING_GUIDE.md docs/MILESTONE_PROMPTS.md docs/PROJECT_STATE.md docs/plans/2026-07-17-milestone-prompt-library.md docs/tutorial/00-project-bootstrap.md scripts/tests/milestone-prompts_test.sh
git commit -m "docs: integrate milestone prompt workflow"
```

提交前确认没有业务源码、Cargo/Go 依赖、ADR、API 或路线图变化。

### Task 7: 内容一致性与学习质量 Review

**Files:**
- Review: `docs/MILESTONE_PROMPTS.md`
- Review: `docs/AI_LEARNING_GUIDE.md`
- Review: `docs/PROJECT_STATE.md`
- Review: `docs/roadmap.md`
- Review: `docs/design/milestone-prompt-system.md`

- [ ] **Step 1: 路线图逐项映射**

用独立上下文逐行对照 M1-M25，检查目标、依赖、测试、风险和非目标。任何专用提示词不得只替换标题；每段至少有一个该里程碑独有的崩溃点、并发问题、格式边界或一致性风险。

- [ ] **Step 2: 教学法 Review**

重点证明：学习者提交当前小节前看不到完整答案；提示层级不会越过用户授权；教程最终仍保留完整可复现代码；概念题、反例和故障场景能支持独立学习验收。

- [ ] **Step 3: Findings 门禁**

P0/P1 必须修复并重新验证或用证据证明无效/降级。P2 必须修复，或记录影响、负责人或目标里程碑、验证办法并由用户决定；P3 可选处理。

### Task 8: 最终验证与交付

**Files:**
- Verify only: entire repository

- [ ] **Step 1: 运行格式与文档专项检查**

Run:

```bash
bash -n scripts/tests/milestone-prompts_test.sh
./scripts/tests/milestone-prompts_test.sh
make docs-check
git diff --check main...HEAD
```

Expected: Bash 语法检查返回 0；25/25 与 5/5 契约测试通过；文档检查返回 0；Diff 无空白错误。

- [ ] **Step 2: 运行仓库全量检查**

Run:

```bash
make check
```

Expected: Cargo metadata、Rust format/clippy/test/doc、Go format/list/vet/test、文档检查、提示词契约测试和工作树指纹回归全部返回 0。只记录真实输出，不预填 benchmark 或测试数字。

- [ ] **Step 3: 核对范围和提交历史**

Run:

```bash
git status --short --branch
git diff --stat main...HEAD
git log --oneline --decorate main..HEAD
```

Expected: 工作树干净；分支只包含设计、计划、提示词、学习导航、事实同步和文档契约测试；没有 M1 业务实现。

- [ ] **Step 4: 交付但不自动推送**

报告完整文件清单、实际验证结果、仍存在的 P2/P3 和当前 Gate。Push、PR、合并与远端 CI 必须分别取得授权，不能由本计划或本地测试成功推断。
