# ADR-0002：选择 LSM-Tree 而不是 B+Tree

## 状态

Accepted

## 背景

项目目标包含 WAL、MemTable、SSTable、Compaction、Bloom Filter 和多版本读取，这些组件天然围绕 LSM-Tree 组织。B+Tree 同样能实现持久 KV，但教学重点会转向页分裂、Buffer Pool 和原地更新。

## 决策

单机存储引擎采用 LSM-Tree：写入先进入 WAL 与 MemTable，冻结后 Flush 为 SSTable，通过后台 Compaction 控制读放大、写放大和空间放大。

## 替代方案

- B+Tree：点查稳定、空间放大低，但随机写、页锁存和崩溃恢复路径不同。
- Append-only Hash：实现简单，但不适合有序 Scan 和多层 Compaction 教学。
- 委托 RocksDB/LevelDB：可用性高，但违反自行实现核心存储能力的目标。

## 选择理由

LSM-Tree 与预期课程目标完全一致，并能在较小项目中覆盖顺序 I/O、不可变文件、版本管理和后台维护。

## 正面影响

- 顺序写路径清晰。
- 自然支持多版本记录和范围扫描。
- 可以系统学习 Flush、Compaction、Bloom Filter 和 Cache。

## 负面影响

- Compaction 与版本回收复杂。
- 需要主动控制读放大、写放大和空间放大。

## 风险

错误的 Compaction 或 Tombstone GC 会造成静默数据丢失，风险高于简单内存 KV。

## 后续工作

M11 前先完成 Snapshot/MVCC；使用模型测试和故障注入验证 Compaction 前后可观察结果一致。
