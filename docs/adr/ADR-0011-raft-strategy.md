# ADR-0011：成熟 Raft 库与单 Raft Group

## 状态

Proposed

## 背景

单机版稳定后需要学习多副本。完全自研 Raft 教学价值高，但在 Election、Membership Change、Snapshot 和大量故障交错下正确性风险与测试成本极高。

## 决策

面向可用的多副本版本推荐采用成熟 Rust Raft 库，并限制为单 Raft Group。自研 Raft 只作为额外教学实验，不能承载可用版的正确性承诺。本决策在 M18 根据当时库生态、许可证和维护状态重新确认。

## 替代方案

- 完全自研 Raft：最完整的教学体验，但验证成本最大。
- 只使用成熟库且不讲算法：实现较稳，但教学价值不足。
- 多 Raft Group + Sharding：接近分布式数据库，但远超第二阶段范围。

## 选择理由

成熟库负责经过大量验证的核心状态机；项目仍自行实现持久化适配、Transport、Apply、Snapshot、ReadIndex、Dedup 和故障 Harness，可以保持足够教学深度。

## 正面影响

- 降低共识算法安全性风险。
- 可以集中理解 Raft 与存储引擎的集成边界。
- 单 Group 使线性一致性验证范围可控。

## 负面影响

- 依赖外部库的模型和升级策略。
- 无法宣称 Raft 核心完全自研。

## 风险

Raft Log、Engine WAL 与 `applied_index` 的双日志原子性，及错误的 Request Dedup 都可能导致重复应用或丢失确认写入。

## 后续工作

M18 比较候选库、确定 Command Envelope 与 Index/Sequence 映射，并建立确定性 Network/Clock/Storage Harness 后再把状态改为 Accepted。
