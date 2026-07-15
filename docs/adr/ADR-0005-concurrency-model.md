# ADR-0005：单 Writer 与并发控制模型

## 状态

Accepted

## 背景

数据库需要并发读取、后台 Flush/Compaction 和可安全关闭的生命周期。过早使用无锁结构会放大序号、WAL 和可见性竞态。

## 决策

首版使用单 Writer 串行化 Sequence、WAL 和 Commit；Reader 并发执行。设置一个 FIFO Flush Worker 和一个 Compaction Worker，命令队列有界。共享版本通过短锁 Clone `Arc` 后在锁外读取。只允许 Worker -> InstallState -> Owned Manifest Writer 的锁链；不持锁执行 `.await`、Channel Wait、Thread Join 或 SSTable I/O。

## 替代方案

- 全局 `Mutex<Everything>`：实现简单，但磁盘 I/O 会阻塞所有 Reader。
- 多 Writer 与细粒度锁：吞吐潜力高，但 WAL 顺序和 Commit 发布复杂。
- Lock-free/Arena 结构：性能好，但内存回收和 unsafe 验证成本高。

## 选择理由

单 Writer 让提交顺序和持久化边界可审计，同时不阻止并发 Reader。后台 Worker 数量固定，便于故障测试和关闭。

## 正面影响

- 死锁面和状态空间较小。
- Commit Sequence 无需独立 Atomic 分配。
- 可以明确设计 Fail Closed 和 Close Barrier。

## 负面影响

- Writer 是潜在吞吐瓶颈。
- 单 Compaction Worker 可能产生积压。

## 风险

提前发布 `visible_seq`、持锁等待 Worker、无界队列或错误锁顺序会导致部分可见、死锁或 OOM。

## 后续工作

M15 用 Benchmark 和 Metrics 定位瓶颈；只有证据充分时引入 Group Commit、ArcSwap 或并行 Compaction。
