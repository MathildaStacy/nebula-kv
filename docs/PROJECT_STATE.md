# NebulaKV 项目状态

> 本文件是仓库开发、学习和代码审查的长期事实基线。修改已经接受的接口、格式或不变量时，必须同时说明原因、兼容性影响、迁移方案，并更新 ADR 与测试。

## 1. 当前版本

- 项目版本：`0.0.0`
- 当前里程碑：`M0 - 项目基线`
- Implemented：M0 实现范围完成；编译代码仍只有构建身份，没有数据库逻辑
- Verified：Public 仓库已经建立；首次发布根 Commit `d4d6c46e54e9000dd8ad72444f6e104d01adb3fb` 的规定 CI 已完成且成功；当前 `main` 的提交绑定状态始终以 [最新 GitHub Actions](https://github.com/MathildaStacy/nebula-kv/actions) 为准
- Gate：M0 已发布，M1 尚未开始；仍须完成 M0 学习面试、由用户明确确认 M0，并另行授权把本文件同步为“允许准备 M1”
- 单机兼容性承诺起点：计划为 M17 的 `v0.1.0`
- 项目根目录：仓库根目录
- License：Apache-2.0
- 文档语言：面向开发者的内容优先中文

## 2. 当前工具链

- Rust：1.97.0，Edition 2021
- Cargo：1.97.0
- Rust Component：`rustfmt`、`clippy`
- Go：1.26.1
- 操作系统目标：Linux

Rust 官方 Channel Metadata 显示 1.97.0（2026-07-07）是当前 Stable；本地和 CI 固定为相同版本。升级工具链必须运行全量验证并更新本文件。

## 3. Implemented：M0 实现范围

- Cargo Workspace 与最小 `nebula-core` Crate。
- Go Module 与最小 BuildInfo Package。
- Rust 核心的 `#![forbid(unsafe_code)]` 门禁。
- 本地统一验证入口与 CI 配置。
- 总体架构、API 契约、故障模型、兼容策略和测试策略。
- M0-M25 路线图。
- 第一批 ADR。
- M0 中文教程。
- 无网络、轻依赖的 Markdown 结构、相对链接和教程镜像自检及其回归测试。
- 版本化完整工作树指纹工具及仓库外临时 Git fixture 回归测试；覆盖 tracked、staged、unstaged、untracked、原始文件字节、mode、符号链接与删除，忽略 Git 忽略文件且不执行 attributes/clean filter。
- [M1-M25 里程碑教学提示词库](MILESTONE_PROMPTS.md)：包含 25 个专用启动提示词和 6 个通用后续提示词；它属于 M0 学习基础设施，不表示对应数据库里程碑已经开始。
- 里程碑提示词契约测试已实现对 25 个专用提示词、共同门禁、教程路径、专属主题、M1 入口编排一致性和通用最终验收独立会话边界的结构检查，并使用 5 个仓库外 mutant 验证拒绝路径。这里描述测试能力，不记录当前工作树已经执行或通过。

M0 的编译代码只报告项目名和当前里程碑，不包含数据库逻辑。

## 4. 未完成功能

以下内容均未实现：

- 公共 DB API、内存参考模型、Put/Get/Delete/Scan。
- Internal Key、WriteBatch Codec。
- WAL、MemTable、SSTable、Manifest、Iterator。
- Bloom Filter、Block Cache、Compaction。
- Snapshot、MVCC、Transaction。
- Rust 网络服务端、Protobuf。
- Go SDK、CLI、Benchmark、Verifier、Admin。
- Metrics、Tracing、故障注入和恢复 Harness。
- Raft、多副本和分布式功能。

## 5. 当前目录

```text
nebula-kv/
├── .gitattributes
├── .gitignore
├── .github/workflows/ci.yml
├── Cargo.toml
├── Cargo.lock
├── LICENSE
├── Makefile
├── README.md
├── rust-toolchain.toml
├── rustfmt.toml
├── crates/
│   └── nebula-core/
│       ├── Cargo.toml
│       ├── src/lib.rs
│       └── tests/scaffold.rs
├── go/
│   ├── go.mod
│   └── internal/buildinfo/
│       ├── buildinfo.go
│       └── buildinfo_test.go
├── scripts/
│   ├── check-docs.sh
│   ├── worktree-fingerprint.sh
│   └── tests/
│       ├── check-docs_test.sh
│       ├── milestone-prompts_test.sh
│       └── worktree-fingerprint_test.sh
└── docs/
    ├── AI_LEARNING_GUIDE.md
    ├── MILESTONE_PROMPTS.md
    ├── PROJECT_STATE.md
    ├── roadmap.md
    ├── adr/
    ├── design/
    │   ├── milestone-prompt-system.md
    │   └── ...
    ├── plans/
    │   ├── 2026-07-17-milestone-prompt-library.md
    │   └── ...
    └── tutorial/
```

Server、Proto、Testkit、SDK、Benchmark、Verifier、Admin 等目录只有在真正使用时才创建。

## 6. 公共 API

M0 尚未暴露数据库公共 API。已接受但尚未实现的契约见 `docs/design/api-contract.md`。

关键默认语义：

- Key 与 Value 都是任意字节；允许空 Key 和空 Value。Key 最大 64 KiB，Value 最大 8 MiB。
- 三层尺寸限制相互独立：归并重复 Key 前的原始 Batch 编码不超过 16 MiB；包含 Header、规范化 Payload 和 CRC 的完整 WAL Frame 不超过 16 MiB；Protobuf 序列化后的完整 RPC Message（包含消息 Envelope，不含 HTTP/2 Framing 与 Metadata）不超过 16 MiB。
- 三层 16 MiB 上限都是 Inclusive，必须分别使用 Checked Arithmetic，并分别测试恰好等于上限和上限 + 1 byte；一层的剩余空间不能抵消另一层超限。
- M4 使用统一且 Checked 的 `estimated_memtable_bytes(batch)` / `approximate_memory_usage` 公式，估算 Internal Key、Value 与固定条目开销；4 MiB 只作为 Freeze/专属 MemTable 调度软目标，不是磁盘契约或 Allocator RSS。
- 当前 Mutable 非空且 Checked `current_estimate + batch_estimate > 4 MiB` 时先 Freeze；`batch_estimate > 4 MiB` 时使用空的专属 MemTable，并在提交后立即 Freeze。三层硬上限保持独立不变。
- Get 明确区分 NotFound 和空 Value。
- Delete 不存在的 Key 幂等成功并写 Tombstone。
- 空 WriteBatch 幂等成功，不写 WAL、不分配 Sequence、不修改 MemTable。
- Scan 使用无符号 Bytewise 排序和 `[start, end)`。
- 默认 Scan Limit 为 1,000；零非法。
- 默认 Durability 为 Sync。
- 新 WAL Segment 使用 `O_CREAT|O_EXCL` 创建，写入并校验 Header 后才接收 Frame。要建立 OS/掉电 durable 点，必须先同步 Segment 文件，再 `fsync` 父目录；目录项首次持久化后，后续 Append 无需每次同步父目录。
- `Sync` 只有在完整 WAL Frame 写入 OS Page Cache、Segment 文件同步成功，并在新 Segment 上完成首次父目录同步后，才可应用、发布并 Ack。
- `Async` 必须先把完整 WAL Frame 经 `write(2)` 写入 OS Page Cache，再完整应用 MemTable、发布 `visible_seq` 后 Ack，但不承诺 OS/VM Crash 或掉电后保留未同步的 Segment 目录项。
- `Periodic` 的 Ack 边界与 `Async` 相同；只有 Segment 文件同步和所有所需父目录同步都成功后才推进 `durable_seq`，默认 100 ms 只是后台调度目标，不是完成 Deadline 或最大丢失窗口。后台文件或目录同步失败不推进 `durable_seq`，并使数据库 Fail Closed；此前 Ack 的写入仍只有 Periodic 的弱持久性承诺。
- `kill -9` 通常保留同一运行内核的 OS Page Cache 和目录状态，因此弱模式常能从 WAL 恢复，但这不是数据已经安全落盘的证明；OS/VM Crash 或掉电会暴露 `Async`/`Periodic` 的丢失窗口。
- Close 幂等；Go Client Close 不关闭远端 DB。
- Commit 结果完整集合是 `DefinitelyNotCommitted`、`Committed` 和 `OutcomeUnknown`。只有提交 Frame 首字节 Append 前的校验、冲突、Sequence 耗尽或其他失败才能返回 `DefinitelyNotCommitted`；满足所选 durability、完整应用 MemTable、发布 `visible_seq` 并成功响应后才是 `Committed`。
- 从 Frame 首字节 Append 到 `visible_seq` 发布前，Write、文件同步、首次父目录同步、MemTable Apply/Publish 的任何可返回错误或检测到的内部不变量失败都必须返回 `OutcomeUnknown`：当前进程不得发布该提交，数据库必须 Fail Closed。所有可检查条件和可预留资源必须在 Append 前处理，使 Apply/Publish 逻辑不可失败。
- Rust Allocator 的进程级 OOM Abort 不能伪装成可捕获 `Result`；客户端通过断连观察到未知结果。成功发布后的 Deadline、断连或 Unavailable 也会让客户端得到 `OutcomeUnknown`，但不要求数据库 Fail Closed。
- Recovery 只裁决完整合法 WAL Frame 是否进入最终数据库状态。当前没有持久 Request ID、Dedup Ledger 或按请求查询 API，Reopen 后客户端通常仍无法无歧义确认原请求；只有业务幂等键或可验证读回足以确认时才能收窄结果，未来持久去重再提供通用确认。未知请求不能盲目或透明重试。
- 事务完整状态是 `Active`、`Committing`、`Committed`、`RolledBack` 和 `Failed`。Commit 与 Rollback 原子竞争 `Active` 的状态转换；Commit 无论 WriteSet 是否为空都必须先取得 `Active -> Committing` 所有权。
- 空 WriteSet 随后执行 `Committing -> Committed`，不进入 Writer 队列、不检查冲突、不分配 Sequence、不写 WAL、不修改 MemTable。重复 Commit 返回 InvalidState；RolledBack 上重复 Rollback 幂等成功，Committed/Failed 上 Rollback 返回 InvalidState。
- 远程事务从 Begin 起使用基于单调时钟的 30 秒绝对租期，只回收 `Active`，不能中断 `Committing`；Snapshot 与 WriteSet 只在首次进入终态时释放一次。
- 事务隔离级别是 Snapshot Isolation + first-committer-wins，不是 Serializable，并允许 Write Skew。

## 7. 文件格式

当前没有实现或冻结的磁盘格式。

已接受的方向：

- 所有数字字段明确宽度、符号、字节序和上限。
- 禁止持久化 Rust 内存布局、`usize` 或原生 Enum Layout。
- WAL 使用 `O_CREAT|O_EXCL` 创建的分段文件、版本化 Header、受限原子 Frame 和 CRC32C；新 Segment 的 durable 顺序是同步文件后同步父目录。
- SSTable 使用 Prefix Compression、Restart Point、Index、Filter、Metadata、Footer、Magic 和 Checksum。
- Manifest 使用带 Framing/CRC 的追加式 VersionEdit 与 CURRENT。
- Internal Key 方向为 User Key 升序、Commit Sequence 降序、Value Type 降序；精确编码在 M2 通过 Golden Test 冻结。
- Commit Sequence 用 `u64` 承载，零表示无提交，合法提交范围是 `1..=(2^56-1)`。
- 每个非空 Batch/Transaction 提交必须用 Checked Arithmetic 恰好分配一个 Sequence；耗尽时必须在提交 Frame 首字节 Append 前返回 `DefinitelyNotCommitted`，后续非空提交也不能再分配，绝不允许截断或回绕。
- 已提交，或被 Recovery 从完整合法 WAL Frame、SSTable、Manifest 状态中接受的 Sequence 永不复用。进程内取号后失败可留下 Gap；最后活动 WAL 中被合法忽略的不完整 EOF Frame 不构成已接受 Sequence，重启后允许重新分配该数值。
- M17 之前格式属于开发格式，允许有记录地修改。

## 8. 网络协议

- 当前协议版本：未实现。
- 已接受的首版方向：gRPC/Protobuf package `nebulakv.v1`。
- Scan 使用服务端流。
- HTTP 只用于 Health/Metrics。
- Protobuf Field Number 永不复用。
- NotFound 是普通业务结果；Corruption 不能映射为 NotFound。
- M13 才创建协议文件和生成代码。

## 9. 关键不变量

1. 一个非空 Batch/Transaction 对应一个 `commit_seq`、一个 WAL Frame，并完整放入一个 MemTable。
2. 持久写顺序为预检 Sequence 上限但不取号、完成 WAL/MemTable 轮转与可预留资源准备、Checked 分配 Sequence、WAL Append、按策略完成文件与所需父目录同步、逻辑不可失败地完整应用 MemTable、发布 `visible_seq`、Ack。
3. Mutable MemTable 冻结后不可再修改，Immutable 按 FIFO Flush。
4. SSTable 安装顺序为 Temp Write、Validate、File Sync、Rename、Directory Sync、Manifest Sync、Version Publish。
5. Manifest 是 Live SSTable 的权威来源；已提交或被 Recovery 接受的完整合法状态中的 Sequence 永不复用，被合法忽略的不完整尾部 Sequence 可在重启后重新分配。
6. File Number 独立且更保守：恢复后的下一个值必须大于 Manifest、WAL/SSTable 文件名和目录中所有可解析观察值。
7. Iterator 固定 Snapshot、SuperVersion、MemTable 和 Version；错误不能伪装为 EOF。
8. Snapshot 捕获与注册原子完成；Compaction GC 使用经过认证的最老 Snapshot。
9. Tombstone 只在没有 Snapshot 需要且下层不可能存在旧值时删除。
10. Bloom Filter 只用于优化，损坏不能导致 False Negative。
11. 不持普通锁执行 `.await`、Channel Wait、Thread Join 或 SSTable I/O。
12. WAL/Manifest 致命错误后 Fail Closed。
13. 只允许忽略最后活动 WAL 尾部的不完整 EOF Frame；中部损坏必须让 Open 失败。

## 10. 当前设计决策

- Rust Core + Rust Server + Go Client/Tools。
- LSM-Tree，不选 B+Tree。
- M0 使用安全 Rust，核心禁止 unsafe；首版不使用 mmap。
- MemTable 首版使用 `BTreeMap`。
- 同步存储 I/O，异步 gRPC 边界。
- 单 Writer，并发 Reader；单 Flush Worker、单 Compaction Worker。
- 简化 Leveled Compaction：L0 可重叠，L1+ 不重叠。
- 每个非空原子 Commit 一个 Sequence Number。
- Snapshot Isolation + first-committer-wins，不声称 Serializable。
- gRPC/Protobuf v1。
- ADR-0011 仍为 Proposed；“成熟 Rust Raft 库 + 单 Raft Group”只是推荐候选方向，必须在 M18 复审后才能成为最终决策。

## 11. 当前依赖

M0 的 Rust 和 Go 代码只使用标准库，没有第三方运行时依赖。文档自检只使用 Bash 与 GNU userland，包括 `awk`、`find`、`sort -z`、`realpath -m`、`cmp` 和 `tar`。工作树指纹生产工具使用 Git、Bash、`mkdir`、`readlink`、`realpath`、`sort -z` 与 `sha256sum`，不依赖 `mktemp`；隔离回归测试自身还使用 `mktemp`、`find`、`stat` 和 `awk`。生产工具不执行 clean filter，不把真实 objects 作为 alternate，也不写入真实 index 或 Git object database。当前 Linux/Ubuntu 环境满足这些前提；检查不使用网络、Python、Node、浏览器或第三方 Markdown 包。

已批准但延迟到首次使用：`thiserror`、`bytes`、CRC32C Library、`tempfile`、`proptest`、`tracing`、`tonic`、`prost`、`tokio`、`criterion` 和 Metrics Library。

Raft Library 只是候选依赖类别；具体库和版本尚未批准，必须在 M18 按 ADR-0011 复审。

批准某项依赖不等于提前把它加入 Manifest；只有对应里程碑真正使用时才添加并说明用途。

## 12. Verified：测试情况

下列记录保留实际执行过的命令、退出码和可观察摘要，但都未绑定完整工作树指纹，也没有原始日志哈希，只能作为历史或诊断背景，不构成当前 `Verified` / `Pass` 结论：

| 日期 | 事实层 | 工作目录 | 可复现命令 | 退出码 |
|---|---|---|---|---|
| 2026-07-15 | 初始 M0 完整验证的历史背景 | 仓库根目录 | `make check` | 0 |
| 2026-07-15 | 发布文档整合后的文档诊断背景 | 仓库根目录 | `make docs-check` | 0 |

第一条保留 2026-07-15 初始 M0 完整 `make check` 退出码为 0 的历史背景。该命令按 `Makefile` 执行 Cargo Metadata、Rust Format/Clippy/Test/Rustdoc、Go Format/List/Vet/Test 和文档检查，当次输出包含 1 个 Rust Scaffold Integration Test 和 1 个 Go BuildInfo Unit Test。文档此后已经整合扩充，因此不把当前文档数量归到这次历史运行，也不以该记录证明当前工作树已经完整通过。

第二条保留 2026-07-15 发布文档整合后执行 `make docs-check` 退出码为 0 的诊断背景：生产检查覆盖 26 个 Markdown、10 个 Mermaid 块和 16 个教程镜像；文档自检回归测试为 6/6 项通过，其中包含 2 个通过场景和 4 个带精确诊断断言的预期失败场景。

两条记录都缺少与完整工作树身份及原始日志的可审计绑定，不能证明 Rust、Go 或文档检查已在当前提交通过。正式的本地发布证据由发布交接记录保存工作树指纹、命令和原始结果；公开后的提交绑定证据以 `main` 最新 GitHub Actions 为准。不得用本段历史退出码或摘要替代当前门禁。

### 12.1 已发布提交绑定证据

| 日期 | Commit | Workflow / Event / Branch | Run | 结论 |
|---|---|---|---|---|
| 2026-07-16 | `d4d6c46e54e9000dd8ad72444f6e104d01adb3fb` | `CI` / `push` / `main` | [29514186765](https://github.com/MathildaStacy/nebula-kv/actions/runs/29514186765) | `status=completed`、`conclusion=success`、`head_sha` 匹配 |

该运行在 GitHub 托管的 Ubuntu Runner 上执行仓库根目录 `make check`，覆盖 Cargo Metadata、Rust Format/Clippy/Test/Rustdoc、Go Format/List/Vet/Test、25 个 Markdown/10 个 Mermaid 块/18 个教程镜像、文档契约 `27/27` 和工作树指纹回归 `25/25`。这条证据只绑定表中的 Commit；后续 `main` Commit 必须以自己的规定 workflow run 为准，不能继承旧 Commit 的成功结论。

## 13. 已知问题

- 尚未实现任何数据库行为。
- WAL、SSTable、Manifest 和 Internal Key 的精确字节布局尚未通过 Golden Test 冻结。
- gRPC Error Detail、流控参数和 Persistent Dedup Ledger 尚未设计到字段级；当前没有通用的请求级 Outcome 查询能力。
- 粗粒度锁和单后台 Worker 是已接受的教学简化，需要后续 Benchmark 验证瓶颈。
- 单机版本不包含 TLS、鉴权、备份、自动修复或滚动升级。
- Mermaid 目前只做代码块结构和根声明检查，未执行真实渲染，完整语法、版本差异与布局问题仍需人工审查。
- 文档脚本依赖 Bash 与 GNU userland；当前 Linux/Ubuntu 环境满足该前提，尚未承诺 BSD/macOS 工具兼容。
- M1-M25 教程正文没有提前生成，将在对应里程碑按已通过小节渐进写入；专用提示词存在或教程骨架创建都不代表数据库功能已经 `Implemented` 或 `Verified`。

## 14. Gate：下一步计划

Public 仓库与首次 `main` CI 已完成。下一步按 [AI 学习指南](AI_LEARNING_GUIDE.md) 第 7 节的第 1 轮完成 M0 学习面试（`M0-L1` 至 `M0-L4`），并等待用户明确确认 M0；之后还要由用户另行授权把本文件同步为“允许准备 M1”，并让该状态同步 Commit 的规定 CI 成功。在学习验收、用户确认、状态同步和新 CI 全部完成前，不得进入 M1 诊断、规划或实现。
