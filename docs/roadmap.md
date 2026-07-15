# NebulaKV 路线图

每个里程碑都必须同步更新测试、ADR、教程和 `docs/PROJECT_STATE.md`，并在进入下一里程碑前获得确认。

| 里程碑 | 目标与主要产出 | 测试与验收 | 依赖 | 主要风险 |
|---|---|---|---|---|
| M0 | Workspace、Go Module、CI、契约、ADR、路线图 | `make check` 通过；没有数据库占位实现 | 无 | 空目录、未使用依赖 |
| M1 | 公共 DB API、Options、Error、内存参考模型 | Key 64 KiB、Value 8 MiB 的 Inclusive 精确边界与各自 +1 byte；空 Batch 可观察语义；API、Error、Close；随机操作与参考模型一致 | M0 | 临时实现污染持久化架构 |
| M2 | Codec、Internal Key、WriteBatch | 归并重复 Key 前的原始 WriteBatch 16 MiB 编码 Inclusive 精确边界与 +1 byte；Golden、Property、损坏输入；Sequence 编码上限与越界拒绝；不 Panic/OOM | M1 | 冻结错误格式 |
| M3 | 分段 WAL、CRC、轮转、Durability、Recovery | 完整 WAL Frame 16 MiB Inclusive 精确边界与 +1 byte；`O_CREAT` + `O_EXCL`、Header；截断、Partial/Torn Write、Checksum、轮转；`kill -9`、OS/VM Crash/掉电、Sync EIO；文件已 Sync 但目录项未 Sync 的 Crash Image；Append 后各故障点的 `OutcomeUnknown`/Fail Closed；完整与不完整尾部的 Sequence 恢复 | M2 | 文件系统语义错误 |
| M4 | BTreeMap MemTable、单 Writer、完整写路径 | Checked Sequence 分配/耗尽/进程内 Gap；统一估算器边界/Overflow、非空 Mutable 轮转、专属 MemTable、Batch 原子性、Apply/Publish 不可失败路径、并发读写与崩溃切点 | M3 | 部分可见、错误序号发布 |
| M5 | Data Block、Prefix Compression、Restart、Seek | Golden、随机 Key、截断和越界 | M2 | 解码越界和内存放大 |
| M6 | SSTable Builder/Reader/Iterator | Reopen、Seek、坏 Footer/Checksum/Version | M5 | Iterator 生命周期 |
| M7 | Manifest、CURRENT、VersionEdit、VersionSet | Replay、截断、原子切换、延迟删除 | M3/M6 | 元数据损坏 |
| M8 | Freeze、FIFO Flush、多源读取、Merge Iterator、WAL 回收 | 落盘切点、并发 Scan/Flush、重复 Reopen | M4/M6/M7 | 最大崩溃一致性耦合点 |
| M9 | Bloom Filter、教学版并发 LRU、统计 | 无 False Negative、容量、淘汰、并发 | M6/M8 | 错误 Cache Key |
| M10 | Snapshot Registry、MVCC/User Iterator | Get/Scan 可见性、释放、随机模型 | M8 | Snapshot 泄漏、错误 GC 水位 |
| M11 | Snapshot-aware 简化 Leveled Compaction | 活跃 Snapshot、Tombstone、失败清理、并发 Scan | M7-M10 | 静默删除可见数据 |
| M12 | SI 事务、状态机、WriteSet、冲突检测 | 五状态表驱动、Commit/Rollback 原子竞争、只读与重复 Commit、Write Skew、冲突、Committing 租期 Barrier、`OutcomeUnknown` | M10/M11 | 把 SI 误称 Serializable |
| M13 | Rust gRPC Server、Stream Scan、限流、Shutdown | Protobuf 序列化后的完整 RPC Message 16 MiB Inclusive 精确边界与 +1 byte；超限、取消、慢消费者、断连、关闭竞态；用可控单调时钟测试 30 秒绝对租期 | M12 | 阻塞任务耗尽 Tokio |
| M14 | Go SDK、Transaction、Scan Iterator、CLI | Rust/Go E2E、Deadline、资源与 Goroutine 泄漏 | M13 | 自动重试非幂等写 |
| M15 | Metrics、Tracing、Rust/Go Benchmark | 指标不变量、Benchmark Smoke | M13/M14 | 测量失真和过早优化 |
| M16 | Fault Controller、Model/Property/Fuzz/Kill/Concurrency 加固 | 完整 WAL/SSTable/Manifest/Txn 故障矩阵 | M12-M15 | Flaky、平台差异 |
| M17 | 单机格式冻结、兼容 Fixture、教程和 v0.1 发布 | 无已知 P0/P1；干净环境发布 E2E | M16 | 兼容承诺过宽 |
| M18 | Raft 边界、库选型、Command Envelope、确定性 Harness | Term/Vote/Message Codec 与模拟测试 | M17 | Raft 模型与引擎错配 |
| M19 | Raft 持久状态、选举、Peer Transport | 丢包、重启投票、Quorum、重新选举 | M18 | HardState 落盘顺序 |
| M20 | 日志复制、Commit/Apply、`applied_index` | Leader 故障、少数派、重复 Apply、追赶 | M19 | Raft Log 与 Engine WAL 双日志 |
| M21 | ReadIndex、Leader 路由、持久请求去重 | Leader Churn、超时重试、线性一致性检查 | M20 | 去重表无界、`OutcomeUnknown` |
| M22 | Raft Snapshot、分块传输、Log Compaction | 中断/损坏安装、重启、落后副本恢复 | M20/M21 | 原子目录切换、空间峰值 |
| M23 | Joint Consensus、成员变更、Leader Transfer | 变更中故障、删除 Leader、重启 | M22 | 错误变更导致失去 Quorum |
| M24 | 分区、乱序、重复、Kill、磁盘错误验证 | 无确认数据丢失、永久分叉、安全性违反 | M23 | 状态空间过大 |
| M25 | 分布式发布、部署与恢复 Runbook | 干净部署、故障 E2E、协议兼容 | M24 | 夸大生产成熟度 |

## 顺序调整说明

- WriteBatch 语义和编码先于 WAL。
- Snapshot/MVCC 先于 Compaction，避免先实现不安全的版本删除规则。
- Manifest 先独立验证，再接入 Flush。
- Recovery、Model 和 Concurrency Test 随模块开始，M16 只做系统性加固。
- 原 M18-M21 的分布式范围过载，因此拆分为 M18-M25。
