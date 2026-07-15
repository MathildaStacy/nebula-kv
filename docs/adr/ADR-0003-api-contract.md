# ADR-0003：公共 API、错误、Scan 与 Close 语义

## 状态

Accepted

## 背景

字节数组数据模型存在空 Key、空 Value、NotFound、无界 Range 和网络超时等容易混淆的边界。Close 与 Commit 重试语义会直接影响持久性和资源回收。

## 决策

允许空 Key 和空 Value；Key 最大 64 KiB，Value 最大 8 MiB。原始 Batch 编码、完整 WAL Frame 和完整 Protobuf RPC Message 各有独立的 16 MiB Inclusive 上限，不能跨层抵消；三层都必须测试恰好等于上限和上限 + 1 byte。各层精确计量范围以 [公共 API 契约](../design/api-contract.md) 为准，避免在 ADR 中复制格式细节。

Get 显式返回 Found；Delete Missing 幂等成功。Scan 使用 Bytewise `[start,end)`，无界端点显式表达，默认 Limit 1,000，零非法。Core Close 幂等且可返回持久化错误；Go Client Close 只关闭本地资源。

Commit 结果分为 `DefinitelyNotCommitted`、`Committed` 和 `OutcomeUnknown`。只有提交 Frame 首字节 Append 前的失败能够确定未提交；从首字节 Append 到 `visible_seq` 发布前的任何可返回错误或内部不变量失败，都必须返回 `OutcomeUnknown` 并使数据库 Fail Closed。成功发布后丢失响应的 Deadline/断连同样返回 `OutcomeUnknown`，但不要求数据库 Fail Closed。

Recovery 只裁决完整合法 WAL Frame 是否进入最终数据库状态。当前没有持久 Request ID、Dedup Ledger 或按请求查询 API，客户端通常不能把恢复状态无歧义关联到原请求；除非业务幂等键或可验证读回足以确认，否则 Reopen 后结果仍是 `OutcomeUnknown`。未来持久去重机制再提供通用请求级确认。

事务状态为 `Active`、`Committing`、`Committed`、`RolledBack` 和 `Failed`。Commit 与 Rollback 原子竞争 `Active` 状态；Commit 无论 WriteSet 是否为空都必须先进入 `Committing`，空 WriteSet 随后不入 Writer、不检查冲突、不分配 Sequence、不写 WAL，而进入 `Committed`。30 秒绝对租期从 Begin 起按单调时钟计算，只回收 `Active`，不能中断 `Committing`；终态资源只释放一次。详细状态表仍以公共 API 契约为准。

## 替代方案

- 禁止空 Key：边界简单，但没有必要限制合法字节空间。
- 用空 Value 表示 NotFound：无法存储真正的空 Value。
- `limit == 0` 表示无限：容易被网络请求滥用导致资源无界。
- 自动重试 Commit：没有持久去重表时可能重复提交。

## 选择理由

显式语义避免哨兵值和模糊错误；资源上限使网络 Scan 与事务不会无限固定 Snapshot。

## 正面影响

- Rust/Go/Protobuf 可以一致表达结果。
- 超时和关闭行为可测试。
- API 不把存储损坏伪装成业务 NotFound。

## 负面影响

- SDK 调用形式比简单 `Get() []byte` 更详细。
- 调用方必须处理 `OutcomeUnknown` 和五状态事务生命周期。

## 风险

若客户端忽略 Found 或自动重试写入，会破坏契约。

## 后续工作

M1 用参考模型冻结本地 API，并验证 Key 64 KiB、Value 8 MiB 的 Inclusive 精确边界与各自 +1 byte、空 Batch 可观察语义、API/Error/Close 语义及随机操作与参考模型一致；M2 验证归并重复 Key 前的原始 WriteBatch 16 MiB 编码，M3 验证完整 WAL Frame 16 MiB，M13 验证 Protobuf 序列化后的完整 RPC Message 16 MiB，三者都覆盖 Inclusive 精确边界与 +1 byte。M12 验证五状态、Commit/Rollback 竞态与租期 Barrier；M13/M14 验证远程错误映射、Deadline 和资源释放。
