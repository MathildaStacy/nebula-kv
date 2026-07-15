# ADR-0004：WAL、Durability 与损坏策略

## 状态

Accepted

## 背景

WAL 决定已确认写入的持久性和重启恢复边界。必须区分写入页缓存、同步到存储和面对损坏时的策略。

## 决策

WAL 使用 64 MiB Segment、版本化 File Header 和带 CRC32C 的受限 Frame。新 Segment 用 `O_CREAT|O_EXCL` 创建，写入并校验 Header 后才接收 Frame。完整 Frame 上限 16 MiB，包含 Header、规范化 Payload 与 CRC；原始 Batch 在重复 Key 归并前也受独立的 16 MiB Inclusive 上限约束。一个原子 Batch/Transaction 对应一个不跨 Segment 的 Frame；合法超大 Batch 可以使用专属 MemTable，但仍只使用一个 Frame。

三种 durability 都必须在 Ack 前把完整 Frame 写入 Linux 内核页缓存，禁止只停留在用户态 Buffer。新 Segment 要形成 OS/VM Crash 或掉电后的 durable 点，必须先同步包含 Header 和目标 Frame 的 Segment 文件，再 `fsync` 父目录。`Sync` 在新 Segment 上的第一个成功 Ack 前完成两步；`Periodic` 只有文件同步与所有所需父目录同步都成功后才推进 `durable_seq`。目录项首次持久化后，后续 Append 不需要每次同步父目录。

`Async` 不主动同步，也不承诺 OS/VM Crash 或掉电后保留未持久化的 Segment 目录项；普通进程崩溃或 `kill -9` 仍应从同一运行内核持有的页缓存和目录状态恢复。`Periodic` 后台默认每 100 ms 尝试同步，但这只是调度目标，调度延迟或同步失败会扩大窗口。

错误结果分为 `DefinitelyNotCommitted`、`Committed` 和 `OutcomeUnknown`。提交 Frame 首字节 Append 前的校验、冲突或 Sequence 错误属于 DefinitelyNotCommitted。从首字节 Append 到 `visible_seq` 发布前的任何可返回错误，包括 Write、文件同步、首次父目录同步、MemTable Apply/Publish 错误或检测到内部不变量失败，都不能证明完整 Frame 未持久化：当前进程不发布，返回 OutcomeUnknown 并 Fail Closed。实现必须在 Append 前完成所有可检查条件和可预留资源的准备，使 Apply/Publish 逻辑不可失败；Rust Allocator 的进程级 OOM Abort 不伪装成可捕获 `Result`，客户端以断连观察 Unknown。

Recovery 只裁决完整合法 Frame 是否进入最终数据库状态；没有持久 Request ID、Dedup Ledger 或按请求查询 API 时，客户端通常无法把恢复状态关联到原请求。除非业务幂等键或可验证读回足以确认，Reopen 后结果仍是 OutcomeUnknown；未来持久去重再提供通用确认。Periodic 后台同步失败同样使数据库 Fail Closed。

Recovery 仅忽略最终活动 WAL 尾部不完整 EOF Frame；该残片携带的 Sequence 不属于已接受状态，重启后允许重新分配其数值。完整合法 Frame 中被 Recovery 接受的 Sequence 永不复用；中部、旧 Segment 或 Checksum 损坏让 Open 失败。

## 替代方案

- 无 Checksum Length Frame：无法可靠区分损坏与合法数据。
- 多 Record 表示一个事务：恢复需要额外事务状态机。
- 每个 Operation 一个 Sequence：产生正常 Snapshot 永不可见的中间版本。
- 遇到损坏自动截断：可能静默丢失已经确认的数据。

## 选择理由

一个提交一个 Frame 使原子性、恢复和教学语义一致；保守损坏策略优先避免静默错误。

## 正面影响

- Batch Recovery 边界清晰。
- 三种 Durability 的数据丢失窗口可以明确测试。
- CRC 与版本字段支持损坏检测和演进。

## 负面影响

- 原始 Batch 与完整 Frame 都受 16 MiB 上限约束，因此有效 Operation Payload 必然小于 16 MiB。
- 默认 Sync 延迟较高。

## 风险

遗漏新 Segment 的首次父目录同步、错误回收 WAL、把 `write()` 成功当成 durable、把 100 ms 当作硬丢失窗口，或把 Append 后、发布前的错误标为 DefinitelyNotCommitted，都会造成数据丢失或重复提交。

## 后续工作

M3 冻结精确字段和 CRC 覆盖范围；分别测试 Kill-9、OS/VM Crash、掉电、Append 前失败、Partial Write、Frame 已持久化但 Sync 返回 EIO、目录同步失败、文件已同步但目录项未同步的 Crash Image、Periodic 延迟与失败，以及 Append 后到发布前每个可返回故障点。Benchmark 证明需要后再加入 Group Commit。
