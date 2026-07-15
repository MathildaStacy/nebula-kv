# ADR-0009：Commit Sequence、MVCC 与 Snapshot Isolation

## 状态

Accepted

## 背景

多键原子提交需要一个清晰的可见时间点。每个 Operation 独立分配 Sequence 会产生事务内部序号范围，并增加 Snapshot 与 GC 的解释成本。

## 决策

每个非空 WriteBatch/Transaction 使用一个全局单调递增 `commit_seq`，用 `u64` 承载但合法范围为 `1..=(2^56-1)`，零表示尚无提交。分配必须 Checked Fail，禁止截断或回绕。已提交，或被 Recovery 从完整合法 WAL Frame、SSTable、Manifest 状态中接受的 Sequence 永不复用；进程内取号后失败允许留下 Gap。最后活动 WAL 中被合法忽略的不完整 EOF Frame 不构成已接受 Sequence，重启后允许重新分配该数值。

批内重复 Key 先按 Last-Write-Wins 归并。空 WriteBatch 是不分配序号的成功 No-op；只读事务 Commit 仍先取得 `Active -> Committing` 所有权，再直接执行 `Committing -> Committed` 并释放 Snapshot，不进入 Writer 队列、不检查冲突、不写 WAL、不分配序号。事务采用 Snapshot Isolation、Read-Your-Writes 和 first-committer-wins 写写冲突检测；不提供 Serializable。

事务状态为 Active、Committing、Committed、RolledBack 和 Failed。所有 Commit 必须先原子地从 Active 转换到 Committing；只有非空 Commit 才进入 Writer 队列，此后 Rollback 和租期到期都不能取消提交。Commit/Rollback 竞争只有一个操作能够赢得 Active 转换。Active 上 Rollback 进入 RolledBack；RolledBack 上重复 Rollback 幂等成功；其他终态上的 Commit/Rollback 返回 InvalidState。

冲突进入 `Failed(Conflict)`，结果为 DefinitelyNotCommitted；提交 Frame 首字节 Append 前的失败进入带确定未提交原因的 Failed；从首字节 Append 到 `visible_seq` 发布前的任何可返回错误或内部不变量失败进入 `Failed(OutcomeUnknown)` 并使数据库 Fail Closed；成功发布进入 Committed。进程级 OOM Abort 由客户端以断连观察为 Unknown，不伪装成可捕获 `Result`。30 秒绝对租期只把 Active 转为 `Failed(LeaseExpired)`。Snapshot 与 WriteSet 在首次进入终态时恰好释放一次。

## 替代方案

- 每个 Operation 一个 Sequence Range：能保留批内历史，但正常 Snapshot 永远看不到中间点。
- Read Committed：实现简单，但同一事务可能不可重复读。
- Serializable OCC/SSI：保证更强，但需要 Read Set、Range/Predicate 冲突。

## 选择理由

Commit Sequence 同时表达 WAL 原子记录、事务提交时间和 Snapshot 边界，最适合当前只包含绝对 Put/Delete 的模型。

## 正面影响

- 多键提交只有一个逻辑可见点。
- Recovery 和 Compaction GC 规则更简单。
- 冲突诊断直接基于最新 Commit Sequence。

## 负面影响

- SI 允许 Write Skew 和某些 Phantom 约束异常。
- Merge/Increment 等相对操作不能直接使用批内归并规则。

## 风险

Snapshot 注册与 Compaction Cutoff 竞态、提前发布 Sequence、Commit/Rollback 竞争未原子化、租期撤销 Committing，或误称 Serializable，都会破坏正确性或用户预期。

## 后续工作

M1 验证空 Batch 可观察语义，以及 Key 64 KiB、Value 8 MiB 的 Inclusive 边界与各自 +1 byte。M2 验证归并重复 Key 前的原始 WriteBatch 16 MiB 编码，并测试 Codec 能表达的最大合法 Sequence、越界拒绝、编码往返与排序 Golden Test；M3 随 WAL/Recovery 验证完整 WAL Frame 16 MiB 边界、完整 Frame 贡献恢复上界，以及不完整 EOF Frame 被忽略后其数值可重分配；M4 随单 Writer 完整写路径测试 Checked 分配、耗尽拒绝和进程内 Gap。M10 实现 Snapshot/MVCC；M12 表驱动覆盖五种状态、Commit/Rollback 竞争、OutcomeUnknown 和只释放一次资源，并通过 Write Skew 测试明确隔离边界。M13 验证完整 RPC Message 16 MiB 边界，并使用可控单调时钟测试 30 秒租期与 Committing Barrier。
