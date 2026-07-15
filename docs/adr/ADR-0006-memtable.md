# ADR-0006：首版使用 BTreeMap MemTable

## 状态

Accepted

## 背景

MemTable 需要有序写入、Point Get、Range Scan、版本记录和可估算内存大小。自研并发 Skip List 涉及随机层高、Arena、指针和内存回收。

## 决策

首版使用 `RwLock<BTreeMap<InternalKey, ValueRecord>>`。M4 实现统一且 Checked 的估算公式：`estimated_memtable_bytes(batch)` 累加规范化条目的 Internal Key、Value 与固定条目开销，Mutable 的 `approximate_memory_usage` 使用同一公式累计。该数值只用于 Freeze 与专属 MemTable 调度，不是磁盘兼容契约，也不保证等于 Allocator RSS。

4 MiB 是该估算值的软目标，不是 Batch 的硬上限。当前 Mutable 非空且 Checked `current_estimate + batch_estimate > 4 MiB` 时，提交前先 Freeze 当前 Mutable；`batch_estimate > 4 MiB` 时，Batch 独占一个空 MemTable，完整提交后立即 Freeze。合法 Batch 仍必须让归并前原始 Batch 编码与包含 Header、规范化 Payload、CRC 的完整 WAL Frame 分别通过各自独立的 16 MiB Inclusive 上限。MemTable 保存全部 Internal Key 版本，不能按 User Key 覆盖；冻结后变为只读 `Arc`，按 FIFO Flush。

## 替代方案

- 自研 Skip List：工业 LSM 常用，但实现与验证成本高。
- Vec + Sort：写入简单，但 Point Get 和持续插入成本差。
- HashMap：点查快，但无法自然支持有序 Scan。

## 选择理由

标准库 BTreeMap 安全、确定，天然支持范围查询，适合先验证持久化和 MVCC 正确性。

## 正面影响

- 不需要 unsafe。
- 测试和迭代行为清晰。
- 可以专注 WAL、Flush 与 Snapshot。

## 负面影响

- 分配和 Cache Locality 不如 Arena Skip List。
- 写锁限制并发写入，但当前本来采用单 Writer。

## 风险

错误地按 User Key 覆盖会破坏 Snapshot；估算公式不统一、Checked 加法遗漏或 Freeze 边界错误会导致无界增长或错误拆分 Batch。

## 后续工作

M4 测试估算器精确边界、Checked Overflow、非空 Mutable 轮转和超目标 Batch 的专属 MemTable；教程比较 BTreeMap 与 Skip List，M15 以后再决定是否实现独立 Arena Skip List 实验。
