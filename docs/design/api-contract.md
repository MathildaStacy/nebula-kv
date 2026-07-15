# 公共 API 契约

## 状态

本文件的设计在 M0 接受，是规范性契约；接受不等于实现，具体 Rust 与 Go API 在后续里程碑实现。

## 数据模型与限制

| 项目 | 契约 |
|---|---|
| Key | 任意字节；允许空 Key；最大 64 KiB |
| Value | 任意字节；允许空 Value；最大 8 MiB |
| 原始 Batch 请求 | 归并重复 Key 前最大 16 MiB，包含 Operation Tag、长度字段、Key 和 Value |
| 完整 WAL Frame | 最大 16 MiB，包含 Frame Header、规范化 Operation Payload 和 CRC |
| 完整 RPC 消息 | Protobuf 序列化后单向最大 16 MiB，包含消息 Envelope，不含 HTTP/2 Framing 与 Metadata |
| 排序 | 将字节视为无符号数，按字典序排列 |
| Scan 区间 | 左闭右开 `[start, end)` |

无界 Scan 端点使用显式的可选 Bound 表达，空字节不能充当无界哨兵。`start == end` 返回空结果；`start > end` 返回参数错误。

所有上限都是 Inclusive，并使用 Checked Arithmetic 计算。原始请求必须在归并重复 Key 前检查，防止大量重复 Operation 造成输入内存放大；归并后的 Batch 还必须连同 WAL Header 与 CRC 一起满足完整 Frame 上限。接近 16 MiB 的原始请求不保证一定能装入 WAL 或 RPC Envelope，超限时在 Append 前返回 ResourceExhausted，禁止拆分原子 Batch。

这些上限作为总体契约同时成立，但首次实现与验收按拥有其编码或 Envelope 的里程碑分开，不能把未来层的边界提前放进 M1：

| 里程碑 | 本里程碑的尺寸边界验收 |
|---|---|
| M1 | Key 64 KiB、Value 8 MiB 的 Inclusive 精确边界与各自 +1 byte；不验收三层 16 MiB 编码 |
| M2 | 归并重复 Key 前的原始 WriteBatch 16 MiB 编码 Inclusive 精确边界与 +1 byte |
| M3 | 包含 Frame Header、规范化 Operation Payload 和 CRC 的完整 WAL Frame 16 MiB Inclusive 精确边界与 +1 byte |
| M13 | Protobuf 序列化后、包含消息 Envelope 的完整 RPC Message 16 MiB Inclusive 精确边界与 +1 byte |

M4 必须实现一套统一且 Checked 的 MemTable 估算规则：`estimated_memtable_bytes(batch)` 累加规范化条目的 Internal Key、Value 和固定条目开销，Mutable MemTable 的 `approximate_memory_usage` 使用同一公式累计。该估算只用于 Freeze 和专属 MemTable 调度，不是磁盘兼容契约，也不保证等于 Allocator RSS。

4 MiB 是该估算值的软目标，不是 Batch 的硬上限。当前 Mutable 非空且 Checked `current_estimate + batch_estimate > 4 MiB` 时，提交前先 Freeze 当前 Mutable；`batch_estimate > 4 MiB` 时，合法 Batch 使用一个空的专属 MemTable，整批提交后立即 Freeze。估算溢出必须在 Append 前拒绝，Batch 不能跨两个 MemTable；原始 Batch、完整 WAL Frame 和完整 RPC Message 的三层硬上限保持不变。

## 操作语义

- `Get` 必须区分 Key 不存在和空 Value。Rust 返回类似 `Option<Bytes>` 的结果；Go 返回 `(value, found, error)`。
- Key 不存在是正常业务结果，不是 I/O 错误或数据损坏。
- 删除不存在的 Key 也成功，并写入 Tombstone，避免有竞态的“先读再删”。
- 同一个 Batch 内，同一 User Key 的最后一次 Put/Delete 生效；Batch 在写 WAL 前完成归并。
- 空 WriteBatch 是幂等成功的 No-op：不写 WAL、不分配 Sequence、不修改 MemTable，也不触发 Flush。
- Scan 按字节序返回可见的用户记录。Tombstone 和被覆盖版本不计入 `limit`。
- 远程 Scan 未提供 `limit` 时，服务端默认 1,000 条；`limit == 0` 非法；正数仍受条数、字节数和执行时间上限约束。

M1 对空 WriteBatch 只验收当时可观察的 No-op：调用成功，可见键值状态与后续 Get/Scan 结果不变，并与参考模型一致。WAL、Sequence、MemTable 等内部效果仍保留为总体契约，分别到拥有这些结构的后续里程碑验证，不能为了 M1 验收提前创建持久化结构。

## 持久化与超时

三种 durability 的 Ack 和故障边界如下：

| 模式 | Ack 前必须完成 | 普通进程崩溃 / `kill -9` | OS/VM 崩溃或掉电 | 说明 |
|---|---|---|---|---|
| `Sync` | 完整 Frame 写入内核页缓存；Segment 文件同步成功；若为新 Segment，首次父目录 `fsync` 成功；完整应用 MemTable；发布 `visible_seq` | 应从 WAL 恢复 | 在文件系统履行同步语义的前提下应恢复 | 默认模式 |
| `Async` | 完整 Frame 写入内核页缓存；完整应用 MemTable；发布 `visible_seq` | 应从仍由内核持有的页缓存恢复 | 未同步写入可能丢失 | Ack 前不能只停留在用户态 Buffer |
| `Periodic` | 与 Async 相同 | 应从仍由内核持有的页缓存恢复 | 只承诺恢复到文件同步与所需父目录同步都成功的 `durable_seq` | 后台默认每 100 ms 尝试同步一次 |

新 WAL Segment 必须用 `O_CREAT|O_EXCL` 创建，并在接收 Frame 前写入、校验版本化 Header。新 Segment 的 durable 点顺序是先同步 Segment 文件，再 `fsync` 父目录；`Sync` 在该 Segment 的第一个成功 Ack 前必须完成两步，`Periodic` 也只有两步都成功后才能推进 `durable_seq`。目录项首次持久化后，后续 Append 无需每次重复同步父目录。目录同步失败若发生在提交 Frame 首字节 Append 后，属于 `OutcomeUnknown` 并使数据库 Fail Closed。

`Async` 不主动同步，也不承诺 OS/VM Crash 或掉电后保存尚未持久化的 Segment 目录项；普通进程崩溃或 `kill -9` 仍保留同一运行内核中的页缓存和目录状态。Periodic 的 100 ms 是调度目标，不是最大数据丢失窗口或完成 Deadline；调度延迟、长时间同步和同步失败都可能扩大窗口。

用户态 `write()` 成功不代表数据已经安全落盘。NebulaKV 的持久性承诺取决于选定的 durability 模式，以及文件系统是否正确履行同步调用。

提交结果分为三类：

| 结果 | 判定条件 | 客户端行为 |
|---|---|---|
| `DefinitelyNotCommitted` | 校验、冲突、Sequence 上限或其他错误发生在第一个 WAL 字节 Append 之前 | 可以根据业务语义重新发起新请求 |
| `Committed` | 所需 durability 已满足，MemTable 已完整应用，`visible_seq` 已发布，并收到成功响应 | 不重试 |
| `OutcomeUnknown` | Frame 首字节 Append 后、`visible_seq` 发布前发生任何可返回错误或内部不变量失败；或成功发布后的响应遇到 Deadline、断连、Unavailable | 不得透明重试；结果保持未知，除非业务幂等键或可验证读回足以确认 |

提交 Frame 首字节 Append 后到 `visible_seq` 发布前，Write、文件同步、首次父目录同步、MemTable Apply/Publish 的任何可返回错误或检测到的内部不变量失败，都无法证明完整 Frame 没有持久化：当前进程不得发布该 Batch，必须返回 `OutcomeUnknown` 并 Fail Closed。实现必须在 Append 前完成全部可检查条件和所有可预留资源的准备，使 MemTable Apply 与 Publish 接口逻辑不可失败。Rust Allocator 的进程级 OOM Abort 不是可捕获 `Result`；客户端会通过断连观察到未知结果，Recovery 再决定完整 Frame 是否进入恢复后的数据库状态。Periodic 后台同步失败同样使数据库 Fail Closed；此前 Ack 的写入仍只具有 Periodic 的弱持久性承诺。

Recovery 只裁决完整合法 WAL Frame 是否进入最终数据库状态；当前没有持久 Request ID、Dedup Ledger 或按请求查询 API，客户端通常无法把恢复状态无歧义关联到某次请求。因此 Reopen 后 Commit Outcome 仍是 `OutcomeUnknown`，除非业务幂等键或可验证读回足以确认；未来持久去重机制再提供通用请求级确认。在保持相同 Snapshot 语义时读请求可以重试，变更与 Commit 请求不得透明重试，也不能创造第四种 Commit Outcome 名称。

## 事务

事务提供 Snapshot Isolation、Read-Your-Writes、原子提交和 first-committer-wins 写写冲突检测。它不提供 Serializable，并允许 Write Skew。

事务开始时捕获一个 `read_seq`。非空成功事务只获得一个 `commit_seq`。提交时，写集中的每个 Key 都不能存在序号大于 `read_seq` 的已提交版本，否则事务以冲突结束。

事务状态与操作结果如下：

| 当前状态 | Commit | Rollback | 30 秒租期到期 | 资源 |
|---|---|---|---|---|
| `Active` | 无论 WriteSet 是否为空都先原子进入 Committing；空 WriteSet 随后直接进入 Committed，非空才入 Writer 队列 | 进入 RolledBack，成功 | 进入 Failed(LeaseExpired) | 首次进入终态时释放 Snapshot/WriteSet |
| `Committing` | 重复调用返回 InvalidState；原提交继续 | 返回 InvalidState，不能取消已开始提交 | 不取消 Commit，由原 Commit 路径决定终态 | 空写集立即进入终态；非空写集保留资源至 Writer 决定终态 |
| `Committed` | InvalidState | InvalidState | No-op | 已释放 |
| `RolledBack` | InvalidState | 幂等成功 No-op | No-op | 已释放 |
| `Failed` | InvalidState | InvalidState | No-op | 已释放 |

Commit 与 Rollback 对 Active 的状态转换必须原子串行化：Commit 先赢得转换时 Rollback 失败；Rollback 先赢得转换时 Commit 失败。空 WriteSet 在取得 `Active -> Committing` 所有权后直接执行 `Committing -> Committed`，不进入 Writer 队列、不检查冲突、不分配 Sequence、不写 WAL。冲突使 Committing 进入 `Failed(Conflict)`，结果为 DefinitelyNotCommitted；Sequence 耗尽或 WAL Append 前失败进入带确定未提交原因的 Failed；Frame 首字节 Append 后、`visible_seq` 发布前的任何可返回错误或内部不变量失败进入 `Failed(OutcomeUnknown)` 并使数据库 Fail Closed；成功发布后进入 Committed。Snapshot 和 WriteSet 只在首次进入终态时释放一次。

远程事务使用从 Begin 开始计算的 30 秒绝对租期，并使用单调时钟；租期只回收 Active，不中断 Committing。服务端还限制写集条数、写入总字节数、扫描字节数和 Scan 时长。Committed、RolledBack 和 Failed 是终态。

## Close 语义

核心 Close 按 `Open -> Closing -> Closed` 转换：拒绝新操作，完成已接受的 Commit，同步活动 WAL，安全停止并 join 后台线程，释放数据库锁。只要保留覆盖当前 MemTable 的 WAL，Close 不要求强制 Flush MemTable。

重复 Close 是幂等操作，并返回首次 Close 保存的结果。Rust `Drop` 只能 best-effort，无法替代可报告同步错误的显式 Close。Go SDK 的 `Close` 只释放本地客户端资源，不关闭远端数据库。

## 计划中的公共 API

以下内容只规定计划 API 的首次实现里程碑，不表示接口已经存在：

M1 的完整验收范围是 Rust 核心公共 API、Options、Error、Close、空 Batch 可观察语义、Key/Value 边界，以及随机操作与内存参考模型一致；不包含原始 WriteBatch 编码、WAL Frame 或 RPC Message 的 16 MiB 边界验收。

| 里程碑 | 计划 API |
|---|---|
| M1 | Rust 核心 `open`、`close`、`put`、`get`、`delete`、`write`、`scan`、`stats` |
| M8 | Rust 核心 `flush` |
| M10 | Rust 核心 `create_snapshot`、`release_snapshot` |
| M11 | Rust 核心 `compact_range` |
| M12 | Rust 核心 `begin_transaction`，以及 Transaction 的 `commit`、`rollback` |
| M13 | Rust 服务端的远程 Put、Get、Delete、BatchWrite、流式 Scan、Begin、Commit、Rollback、Stats 与 Health 端点 |
| M14 | Go SDK `Dial`、`Close`、`Put`、`Get`、`Delete`、`BatchWrite`、`Scan`、`Begin`、`Commit`、`Rollback`、`Stats`、`Health` |

未到对应里程碑时，不得提前创建 Trait、Struct、函数、RPC、Protobuf、Go Package、空目录或其他占位接口。到达里程碑后仍须先按路线图和测试策略完成规划与验收，不能仅凭本表生成实现。
