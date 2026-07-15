# 不变量与故障模型

## 支持的故障模型

第一阶段面向 Linux 单进程和本地文件系统，例如 ext4 或 XFS。恢复能力依赖成功返回的 `fdatasync`、文件 `fsync`、同一文件系统内的原子 `rename` 和目录 `fsync` 符合操作系统约定。

测试将分别覆盖进程退出/`kill -9`、在显式持久化点模拟的 OS/VM 崩溃或掉电、短写、部分写、截断、Checksum 损坏、遗留临时文件和 I/O 错误。普通进程崩溃不会清空内核页缓存，不能与 OS/掉电故障使用同一丢失语义。

本设计不承诺从撒谎的存储控制器、永久介质损坏、弱语义网络文件系统、任意内核缺陷中恢复，也不承诺修复静默位错误。Checksum 只能检测部分损坏，不能修复数据。

## 写入与可见性不变量

1. 一个非空 WriteBatch 或 Transaction 只使用一个 `commit_seq`、一个完整 WAL Frame 和一个 MemTable。
2. 写 WAL 前归并重复 Key。该规则只适用于绝对 Put/Delete；未来加入 Merge 时必须重新设计。
3. 顺序固定为：校验、冲突检测、估算并准备所有可预留资源、Checked 分配序号、把完整 WAL Frame 写入内核页缓存、执行配置要求的文件与目录同步、逻辑不可失败地完整应用 MemTable、发布 `visible_seq`、返回成功。
4. Reader 以 Acquire 语义读取 `visible_seq`，再固定一个一致的 SuperVersion；不能直接读取未按 Snapshot 过滤的最新 Internal Key。
5. M4 使用统一且 Checked 的估算公式：`estimated_memtable_bytes(batch)` 累加规范化条目的 Internal Key、Value 与固定条目开销，Mutable 的 `approximate_memory_usage` 使用同一公式累计。它只用于调度，不是磁盘契约或 Allocator RSS。
6. 当前 Mutable 非空且 Checked `current_estimate + batch_estimate > 4 MiB` 时，先 Freeze 当前 Mutable；`batch_estimate > 4 MiB` 时使用空的专属 MemTable，完整提交后立即 Freeze。三层 16 MiB 硬上限不变，Batch 不能跨 WAL Segment 或 MemTable。
7. MemTable 在 Mutable 阶段只追加；冻结后永不修改。
8. 空 WriteBatch 不写 WAL、不分配 Sequence、不修改 MemTable。只读事务 Commit 仍必须先原子执行 `Active -> Committing`，再直接执行 `Committing -> Committed` 并释放 Snapshot/WriteSet；它不进入 Writer 队列、不检查冲突、不写 WAL、不分配 Sequence、不修改 MemTable。
9. 提交 Frame 首字节 Append 前的失败才能判定 DefinitelyNotCommitted。从首字节 Append 到 `visible_seq` 发布前，任何可返回错误或检测到的内部不变量失败都必须返回 OutcomeUnknown，禁止发布 Batch，并使数据库 Fail Closed。
10. Async/Periodic 的 Ack 前不能残留未写入内核的用户态 Buffer；普通进程崩溃后应能重放完整 Frame。OS/VM 崩溃或掉电时只保证恢复到最后成功同步的 `durable_seq`。
11. 新 WAL Segment 使用 `O_CREAT|O_EXCL` 创建，写入并校验 Header 后才接收 Frame。新 Segment 的 durable 点必须先同步 Segment 文件，再 `fsync` 父目录；Sync 的首个 Ack 和 Periodic 的 `durable_seq` 推进都必须等待所需两步成功。目录项持久化后，后续 Append 不需要每次同步父目录。
12. Async 不承诺 OS/VM Crash 或掉电后保留未同步的 Segment 目录项，但普通进程崩溃语义不变。Periodic 的 100 ms 是后台同步调度目标，不是硬 Deadline 或最大丢失窗口；文件或所需父目录同步失败不得推进 `durable_seq`。
13. MemTable Apply/Publish 路径必须在 Append 前完成所有可检查条件和可预留资源的准备，并设计为逻辑不可失败；若仍产生可返回错误或检测到内部不变量失败，按 OutcomeUnknown 处理。Rust Allocator 的进程级 OOM Abort 不包装为 `Result`，客户端以断连观察 Unknown，Recovery 决定完整 Frame 是否被接受。

## Flush、Manifest 与文件不变量

1. Immutable MemTable 按 FIFO Flush。只有连续的 `durable_flushed_seq` 前沿才能使 WAL Segment 过期。
2. SSTable 安装顺序固定为：写临时输出、校验、同步文件、rename、同步目录、同步一条 Manifest Edit、发布新 Version。
3. Flush 失败时保留 Immutable MemTable 及覆盖它的 WAL。
4. 一次 Compaction 必须在同一条 VersionEdit 中添加全部输出并删除全部输入。
5. 已提交，或被 Recovery 从完整合法 WAL Frame、SSTable、Manifest 状态中接受的 Sequence 永不复用。进程内取号后失败允许产生 Gap，但不回退或回绕；最后活动 WAL 中被合法忽略的不完整 EOF Frame 不构成已接受 Sequence，重启后允许重新分配该数值。
6. File Number 使用独立的保守规则：Recovery 的下一个值必须大于 Manifest、WAL/SSTable 文件名和目录扫描中所有可解析观察到的 File Number。
7. L0 文件允许重叠；L1 及以上按 User Key Range 不重叠。
8. 文件正常路径为 `Pending -> DurableUnreferenced -> Live -> Obsolete -> Unreferenced -> Deleted`。允许 `Pending -> Deleted` 清理构建/校验失败输出；仅在恢复能够证明文件未被 Manifest 引用时，允许 `DurableUnreferenced -> Deleted` 清理 Orphan。
9. 只有替换它的 Manifest Edit 已持久化，而且旧 Version、Iterator、Table Reader 和 Cache 引用全部释放后，才能删除输入文件。

## Snapshot、Iterator 与 Compaction 不变量

1. 捕获 Snapshot Sequence 和注册 Snapshot 必须是一个原子动作。
2. Iterator 在整个生命周期固定 Snapshot Guard、SuperVersion、MemTable 和 Version。底层错误必须向上传播，不能伪装成 EOF。
3. 远程慢 Scan 必须有 Deadline 和资源上限，因为它固定的 Snapshot 会阻止版本 GC 和文件删除。
4. Compaction 保留所有比最老活动 Snapshot 更新的版本，以及第一个不新于该 Snapshot 的版本。
5. 只有没有活动 Snapshot 需要 Tombstone，且更低层不可能存在旧值时才能删除它。第一版只在能够证明是 Bottommost Compaction 时删除。
6. Bloom Filter 只是优化。Filter 损坏不能产生 False Negative；Reader 必须退化为真实读取或报告损坏。

## 恢复策略

Open 首先获取数据库排他锁，然后重放 CURRENT 和 Manifest、验证所有被引用的 SSTable、重放 `durable_flushed_seq` 之后的完整合法 WAL Record、从已接受状态恢复 Sequence 上界、把下一个 File Number 提升到所有可解析观察值之上、创建新 WAL、发布恢复后的状态，最后只删除能够证明是孤儿的临时文件。

仅允许忽略最后一个活动 WAL 尾部不完整的 EOF Frame。Checksum 不匹配、被 Manifest 引用的 SSTable 缺失、旧 WAL 损坏或文件中部损坏都必须让 Open 返回 Corruption。自动恢复不能把数据损坏静默转换为 NotFound。

Recovery 只能裁决完整合法 WAL Frame 是否进入最终数据库状态。当前没有持久 Request ID、Dedup Ledger 或按请求查询 API，客户端通常不能把恢复状态无歧义关联到原请求；除非业务幂等键或可验证读回足以确认，否则 `OutcomeUnknown` 在 Reopen 后仍然 Unknown。

## 并发与关闭不变量

- 一个 Writer 独占 WAL Append 和 Sequence 分配。
- 执行 RPC `.await`、Channel 等待、Thread Join、用户回调或 SSTable Data I/O 时不能持有普通锁。
- 唯一允许的嵌套路径是 Worker -> InstallState -> 其内部拥有的 Manifest Writer。Lifecycle、Snapshot、Transaction、MemTable 和 Cache 锁都是叶锁，不互相嵌套。
- WAL 或 Manifest 发生致命错误后，数据库必须 Fail Closed，禁止继续发布写入。
- Close 停止接入、排空已接受的 Writer 工作、同步 WAL、安全完成或放弃安装任务、停止后台线程、无锁 Join、只删除无引用文件，最后释放数据库锁。
