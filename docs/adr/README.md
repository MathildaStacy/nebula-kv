# NebulaKV 架构决策记录

ADR（Architecture Decision Record）用于记录迁移成本高、会影响多个里程碑的技术决策。已经接受的 ADR 不能被静默修改；改变决策时必须新增 ADR，并把旧记录标记为 Deprecated 或 Superseded。

## 状态含义

- `Proposed`：推荐方向已形成，但将在指定里程碑重新确认。
- `Accepted`：设计决策已经接受；对应实现出现后必须遵守。
- `Deprecated`：不建议继续使用，但可能仍需兼容。
- `Superseded`：已经由另一份 ADR 替代。

> **状态边界：** `Accepted` 只表示设计决策已经接受，不表示对应功能已实现或验证通过。实现状态必须以 [PROJECT_STATE](../PROJECT_STATE.md) 为准。

## 决策索引

| ADR | 标题 | 状态 | 首次约束实现 |
|---|---|---|---|
| [ADR-0001](ADR-0001-language-and-monorepo.md) | Rust + Go 与 Monorepo 边界 | Accepted | M0 |
| [ADR-0002](ADR-0002-lsm-tree.md) | 选择 LSM-Tree 而不是 B+Tree | Accepted | M1（存储路线约束开始） |
| [ADR-0003](ADR-0003-api-contract.md) | 公共 API、错误、Scan 与 Close 语义 | Accepted | M1 |
| [ADR-0004](ADR-0004-wal-and-durability.md) | WAL、Durability 与损坏策略 | Accepted | M3 |
| [ADR-0005](ADR-0005-concurrency-model.md) | 单 Writer 与并发控制模型 | Accepted | M4 |
| [ADR-0006](ADR-0006-memtable.md) | 首版使用 BTreeMap MemTable | Accepted | M4 |
| [ADR-0007](ADR-0007-io-mmap-and-unsafe.md) | 同步 I/O、不使用 mmap、核心禁止 unsafe | Accepted | M0（unsafe 门禁）/ M3（同步 I/O 与 mmap） |
| [ADR-0008](ADR-0008-sstable-manifest-compaction.md) | SSTable、Manifest 与简化 Leveled Compaction | Accepted | M5 |
| [ADR-0009](ADR-0009-mvcc-and-transactions.md) | Commit Sequence、MVCC 与 Snapshot Isolation | Accepted | M1（空 Batch）/ M2（Sequence 编码）/ M3（恢复）/ M4（分配）/ M10（MVCC）/ M12（事务） |
| [ADR-0010](ADR-0010-grpc-protocol.md) | gRPC/Protobuf v1 网络协议 | Accepted | M13 |
| [ADR-0011](ADR-0011-raft-strategy.md) | 成熟 Raft 库与单 Raft Group | Proposed | M18（复审） |

## 文件命名

采用 `ADR-NNNN-short-title.md`。每份记录必须包含模板中的全部章节，不能使用 `TBD` 作为已接受决策的内容。
