# NebulaKV 总体架构

## 1. 定位与边界

NebulaKV 是正确性优先的教学型 LSM-Tree 数据库。Rust 负责单机存储引擎和服务端，Go 负责 SDK、CLI、压测、验证和后续运维工具。单机阶段在 M17 结束；M18 开始评估多副本阶段。ADR-0011 当前仍是 Proposed，只推荐“成熟 Rust Raft 库 + 单 Raft Group”的候选方向，必须在 M18 复审后才能成为最终决策；分片和分布式事务不在当前路线图范围内。

M0 只记录架构与契约。当前项目版本是 `0.0.0`，磁盘格式版本和网络协议版本都尚未实现；文中的 v1 只表示设计目标。当前编译代码只是工具链骨架，各数据库模块在对应实施里程碑才创建。

## 2. 系统架构

```mermaid
flowchart LR
    CLI[Go CLI] --> SDK[Go SDK]
    BENCH[Go 压测工具] --> SDK
    VERIFY[Go 验证工具] --> SDK
    SDK --> RPC[Rust gRPC 服务端]
    RPC --> LIMIT[准入 / Deadline / 流控]
    LIMIT --> BRIDGE[有界阻塞任务桥]
    BRIDGE --> API[nebula-core DB API]
    API --> WRITER[单 Writer 协调器]
    API --> READ[读取路径]
    API --> TXN[MVCC / 事务]
    WRITER --> WAL[(WAL)]
    WRITER --> MEM[Mutable MemTable]
    READ --> SV[SuperVersion]
    SV --> MEM
    SV --> IMM[Immutable MemTable]
    SV --> VER[Version / SSTable]
    FLUSH[Flush Worker] --> INSTALL[InstallState]
    COMPACT[Compaction Worker] --> INSTALL
    INSTALL --> MANIFEST[(Manifest)]
    INSTALL --> SV
    VER --> CACHE[Block Cache]
    VER --> SST[(SSTable 文件)]
```

存储核心使用同步文件 I/O。gRPC/Protobuf v1 是尚未实现的异步网络边界目标；未来 Tonic 网络层通过有界 Blocking Pool 调用同步核心，普通锁不能跨 `.await` 持有。

## 3. 模块职责

### Rust

| 模块或 Crate | 职责 | 首次创建 |
|---|---|---|
| `nebula-core::db` | DB API、Options、生命周期、Stats | M1 |
| `error` | 稳定错误分类、错误源和跨层转换 | M1 |
| `codec` | 有界整数、长度和 Internal Key 编解码 | M2 |
| `wal` | Segment、Frame、同步策略、Recovery | M3 |
| `fs` | OS 文件操作边界、目录同步和可注入故障点 | M3 |
| `memtable` | Mutable/Immutable 有序状态 | M4 |
| `sstable::block` | Data Block、Prefix Compression、Restart、Seek | M5 |
| `sstable::table` | Builder、Reader、Index、Footer | M6 |
| `manifest`、`version` | VersionEdit、CURRENT、Version 生命周期 | M7 |
| `iterator::block` | Data Block 遍历与 Seek | M5 |
| `iterator::table` | Table 内跨 Block 遍历 | M6 |
| `iterator::merge` | MemTable 与 SSTable 多源归并 | M8 |
| `iterator::mvcc` | Snapshot 可见性过滤 | M10 |
| `iterator::user` | User Key 去重与 Tombstone 隐藏 | M10 |
| `cache` | Bloom Policy 与教学版 LRU | M9 |
| `mvcc` | Snapshot Registry 与可见性 | M10 |
| `compaction` | Picker、Merge Job、安全版本回收 | M11 |
| `transaction` | SI 状态机与冲突检测 | M12 |
| `nebula-proto` | 版本化 Protobuf 和 Rust 生成类型 | M13 |
| `nebula-server` | gRPC、限流、Session、优雅关闭 | M13 |
| `nebula-testkit` | 参考模型和故障注入 | M1（首次用于参考模型） |

Core 不依赖 Tokio、RPC 类型或 Go 客户端语义。

### Go

| Package | 职责 | 首次创建 |
|---|---|---|
| `client` | 支持 Context 的公共 SDK | M14 |
| `internal/wire` | Protobuf 生成类型 | M14 |
| `cmd/nebulakv` | 只依赖 SDK 的 CLI | M14 |
| `cmd/kvbench` | 压测入口 | M15 |
| `internal/workload` | 与协议解耦的 Workload | M15 |
| `cmd/kvverify` | 模型与恢复验证 | M16 |
| `cmd/nebula-admin` | 多副本版管理工具 | M23 |

## 4. 数据与格式方向

User Key 与 Value 都是任意字节数组；Comparator 是无符号 Bytewise 字典序。M2 计划冻结的 Internal Key 方向如下：

```text
InternalKey         = UserKey || fixed64_le((commit_seq << 8) | value_type)
value_type          = 0x00 Delete, 0x01 Value
MAX_SEQUENCE_NUMBER = (1 << 56) - 1
```

必须使用显式 Comparator：User Key 升序、Commit Sequence 降序、Value Type 降序。直接比较带小端 Trailer 的完整字节串是错误的。

这只是计划中的 v1 格式方向，当前没有已实现或已冻结的磁盘格式。

`commit_seq` 使用 `u64` 承载，但合法提交范围只有 `1..=MAX_SEQUENCE_NUMBER`；零表示尚无提交的初始可见点。非空提交必须使用 Checked Arithmetic 分配；耗尽时必须在 WAL Append 开始前失败，事务进入 `Failed(SequenceExhausted)` 并返回 `DefinitelyNotCommitted`，后续非空写也不能再分配序号，绝不允许截断或回绕。

每个非空 Batch 或 Transaction 只使用一个 `commit_seq`。不同 Key 可以共享序号，因为该序号表示同一个原子提交。Snapshot 只看见序号不大于其 `read_seq` 的记录。

Sequence 不复用只约束已经提交，或被 Recovery 从完整合法 WAL Frame、SSTable、Manifest 状态中接受的 Sequence。进程内已经取号但未提交可以留下 Gap，计数器不能回退或回绕；最后活动 WAL 中被合法忽略的不完整 EOF Frame 不属于已接受状态，其携带的数值在重启后允许重新分配。File Number 使用更保守的独立规则：Recovery 的下一个 File Number 必须大于 Manifest、WAL/SSTable 文件名及目录扫描中所有可解析观察到的 File Number。

尺寸限制按编码层分别计算，而且都包含上限值：Key 不超过 64 KiB，Value 不超过 8 MiB；归并重复 Key 前的原始 WriteBatch 编码不超过 16 MiB；包含 Header、规范化 Payload 和 CRC 的完整 WAL Frame 不超过 16 MiB；Protobuf 序列化后的完整 RPC Message 不超过 16 MiB。每层都使用 Checked Arithmetic 独立检查，任一层超过对应上限 1 byte（即上限 + 1 byte）就在 WAL Append 前拒绝，不能用另一层的余量抵消。

空 WriteBatch 是不分配序号的成功 No-op。空 WriteSet 的事务 Commit 仍必须先原子取得 `Active -> Committing` 所有权，再以 `Committing -> Committed` 结束并释放 Snapshot/WriteSet；它不做冲突检查、不分配序号、不写 WAL，也不修改 MemTable。

## 5. 写入流程

```mermaid
sequenceDiagram
    participant C as 调用方
    participant W as Writer
    participant L as WAL
    participant M as MemTable
    participant V as visible_seq
    C->>W: 有界 WriteBatch 请求
    W->>W: 分层校验、归并、估算并预检 Sequence 上限
    alt 空 WriteBatch
        W-->>C: Committed No-op
    else 非空 WriteBatch
        alt SequenceExhausted
            W-->>C: DefinitelyNotCommitted
        else Sequence 可用但尚未取号
            W->>L: 必要时以 O_CREAT + O_EXCL 新建 Segment，写入并校验 Header
            W->>M: 必要时轮转并准备目标 MemTable 与可预留资源
            alt Append 前准备失败
                W-->>C: DefinitelyNotCommitted
            else 准备完成
                W->>W: Checked 分配 commit_seq
                W->>L: Append 完整 Frame，并尝试完成所需文件/目录同步
                alt Frame 首字节 Append 后、visible_seq 前任一可返回错误或不变量失败
                    W->>W: DB 进入 Fail Closed，停止后续写
                    W-->>C: OutcomeUnknown
                else 全路径无错
                    W->>M: 逻辑不可失败地插入完整 Batch
                    W->>V: Release-store commit_seq
                    W-->>C: Committed
                end
            end
        end
    end
```

WAL Append 必须早于 MemTable 修改；完整应用 MemTable 后才能发布 `visible_seq`。新 WAL Segment 使用 `O_CREAT|O_EXCL` 创建，写入并校验版本化 Header 后才接收 Frame。要让新 Segment 在 OS/VM Crash 或掉电后可发现，durable 点的顺序必须是先同步包含 Header 和目标 Frame 的 Segment 文件，再 `fsync` 父目录以持久化首次目录项。`Sync` 在新 Segment 上的第一个成功 Ack 前必须完成两步；`Periodic` 只有文件同步以及所有尚欠的父目录同步都成功后才推进 `durable_seq`。目录项已经持久化后，后续 Append 的同步不需要每次重复 `fsync` 父目录。

`Async` 必须等完整 `write(2)` 进入 OS Page Cache，但不承诺 OS/VM Crash 或掉电后仍存在尚未同步的 Segment 目录项；普通进程崩溃和 `kill -9` 不会主动清空内核页缓存或撤销同一内核中的目录项，因此其恢复语义保持不变。`Periodic` 的 Ack 边界与 `Async` 相同，后台同步周期只是调度目标，不是持久性保证。`write(2)` 成功本身不等于数据已安全落盘。

Append 开始前的校验、冲突、Sequence 耗尽和可预见的资源错误返回 `DefinitelyNotCommitted`。提交 Frame 的第一个 WAL 字节一旦 Append，在 `visible_seq` 发布前发生的任何可返回错误，包括 Write、文件同步、首次父目录同步、MemTable Apply/Publish 路径错误或检测到内部不变量失败，都返回 `OutcomeUnknown`；当前进程不得发布该提交，数据库必须 Fail Closed 并要求 Close/Reopen/Recovery。所有可检查条件以及可预留资源必须在 Append 前处理，MemTable 完整 Apply 与 `visible_seq` 发布路径在接口上设计为逻辑不可失败；Rust Allocator 的进程级 OOM Abort 不能伪装成可捕获的 `Result`，此时客户端从断连观察到未知结果，由 Recovery 决定完整 Frame 是否进入恢复后的数据库状态。

Recovery 只能决定一个完整合法 WAL Frame 是否进入最终数据库状态。当前没有持久 Request ID、Dedup Ledger 或按请求查询 API，客户端通常不能把恢复后的某条数据无歧义关联到原请求，因此 `OutcomeUnknown` 不会仅因 Reopen 而自动变成 `Committed` 或 `DefinitelyNotCommitted`。只有业务幂等键或可验证读回足以确认时，调用方才能自行收窄结果；未来持久去重机制再提供通用请求级确认。

Batch 不能跨 WAL Segment 或 MemTable，容量不足时要在分配序号前轮转。M4 使用统一且 Checked 的估算规则：`estimated_memtable_bytes(batch)` 累加规范化条目的 Internal Key、Value 和固定条目开销，Mutable MemTable 的 `approximate_memory_usage` 使用同一公式累计。该数值只驱动 Freeze 与专属 MemTable 调度，不是磁盘兼容契约，也不保证等于 Allocator RSS。

4 MiB 是该估算值的软目标。当前 Mutable 非空且 `current_estimate + batch_estimate > 4 MiB` 时，先 Freeze 当前 Mutable；`batch_estimate > 4 MiB` 时，Batch 放入一个空的专属 MemTable，并在完整提交后立即 Freeze。所有加法使用 Checked Arithmetic，并在 Append 前完成；原始 Batch、完整 WAL Frame 和 RPC Message 的三层硬上限保持不变。

## 6. 读取流程

```mermaid
flowchart TD
    A[进入操作门] --> B[读取 visible_seq 或使用 Snapshot]
    B --> C[固定一个 SuperVersion]
    C --> D[构造 LookupKey]
    D --> M[查询 Mutable]
    D --> I[查询 Immutable]
    D --> L0[查询所有重叠 L0]
    D --> LN[每个 L1+ 查询一个 Range 候选]
    M --> R[选择不新于 Snapshot 的最高序号]
    I --> R
    L0 --> R
    LN --> R
    R -->|Value| V[返回 Value]
    R -->|Tombstone| N[返回 NotFound]
    R -->|I/O 或 Checksum 错误| E[返回显式错误]
```

Reader 必须跨全部来源按 Sequence 决策，不能在看到旧 Value 后提前结束而漏掉新 Tombstone。Bloom Filter 只能跳过确定不存在的 SSTable，不能把损坏转换成 NotFound。

## 7. Flush 流程

```mermaid
sequenceDiagram
    participant F as Flush Worker
    participant I as InstallState
    participant D as 文件系统
    participant M as Manifest
    F->>I: 认领最老 Immutable 与 File Number
    F->>D: 构建并校验临时 SSTable
    F->>D: File Sync、Rename、Directory Sync
    F->>I: 获取 Install Mutex
    I->>M: 写 AddFile 与连续 Flush 前沿
    M->>M: 同步 Manifest
    I->>I: 发布 Version 并移除 Immutable
    I->>I: 标记完全覆盖的 WAL 为 Obsolete
```

Flush 使用 FIFO，从而可以用一个连续的 `durable_flushed_seq` 表示 WAL 覆盖范围。Flush 失败必须保留 Immutable MemTable 及对应 WAL。

## 8. Compaction 流程

```mermaid
sequenceDiagram
    participant C as Compaction Worker
    participant I as InstallState
    participant S as Snapshot Registry
    participant D as 文件系统
    participant M as Manifest
    C->>I: 固定输入文件并认领 Range
    C->>S: 获取认证的最老 Snapshot
    C->>C: Merge 并应用保守 MVCC 回收规则
    C->>D: 写入、校验、同步、Rename 输出
    C->>D: 同步目录
    C->>I: 确认输入仍为 Live
    I->>M: 原子 DeleteInputs + AddOutputs
    M->>M: 同步 Manifest
    I->>I: 发布新 Version
```

L0 允许重叠；L1 及以上按 User Key Range 不重叠。第一版只有一个 Compaction Worker。输出文件接近目标大小时切分，但不能在同一个 User Key 的多个版本之间切分。

## 9. 崩溃恢复流程

```mermaid
flowchart TD
    A[获取数据库排他 LOCK] --> B[读取 CURRENT 并重放 Manifest]
    B --> C{Format、Comparator 和 Live SSTable 有效?}
    C -->|否| X[以 Corruption 终止 Open]
    C -->|是| D[恢复 durable_flushed_seq]
    D --> E[重放更新的完整 WAL Frame]
    E --> F{WAL 扫描结果}
    F -->|Clean EOF| H[接收完整合法记录]
    F -->|最后活动 WAL 的截断或不完整 EOF Frame| G[忽略尾部残片]
    F -->|Checksum 不匹配或中部/旧 WAL 损坏| X
    G --> H
    H --> HSEQ[从已接受的完整合法状态恢复 Sequence 上界]
    HSEQ --> HFILE[File Number 大于所有可解析观察值]
    HFILE --> I[以 O_CREAT + O_EXCL 创建新 WAL，写入并校验 Header]
    I --> J[发布恢复后的 SuperVersion]
    J --> K[删除可证明的临时或孤儿文件]
    K --> L[开放请求入口]
```

恢复策略必须保守，不能静默把损坏数据当作不存在。

## 10. 事务提交流程

```mermaid
sequenceDiagram
    participant C as 调用方
    participant T as Transaction
    participant R as Snapshot Registry
    participant W as 单 Writer
    participant L as WAL
    participant M as MemTable
    participant V as visible_seq
    T->>R: 原子捕获并注册 read_seq
    T->>T: 读取 Snapshot 与本地 WriteSet Overlay
    C->>T: Commit()
    T->>T: 原子 Active -> Committing，取得提交所有权
    alt 状态转换失败
        T-->>C: DefinitelyNotCommitted / InvalidState
    else 空 WriteSet
        T->>T: Committing -> Committed，释放终态资源
        T-->>C: Committed，不检查冲突/不分配 Sequence/不写 WAL
    else 非空 WriteSet
        T->>W: 提交 WriteSet
        W->>W: 单 Writer 临界区内执行 first-committer-wins 检查
        alt latest_seq(write keys) > read_seq
            W->>T: Failed(Conflict)，释放终态资源
            T-->>C: DefinitelyNotCommitted
        else 无冲突
            W->>W: 估算目标并预检 Sequence 上限
            alt SequenceExhausted
                W->>T: Failed(SequenceExhausted)，释放终态资源
                T-->>C: DefinitelyNotCommitted，WAL Append 未开始
            else Sequence 可用但尚未取号
                W->>L: 必要时新建并校验 Segment Header
                W->>M: 轮转并准备目标 MemTable 与可预留 Apply 资源
                alt Append 前准备失败
                    W->>T: Failed(Preparation)，释放终态资源
                    T-->>C: DefinitelyNotCommitted
                else 准备完成
                    W->>W: Checked 分配 commit_seq
                    W->>L: Append Frame，并尝试完成所需文件/目录同步
                    alt Frame 首字节 Append 后、visible_seq 前任一可返回错误或不变量失败
                        W->>T: Failed(OutcomeUnknown)，释放终态资源
                        W->>W: DB Fail Closed，停止后续写
                        T-->>C: OutcomeUnknown
                    else 全路径无错
                        W->>M: 逻辑不可失败地应用完整 WriteSet
                        W->>V: 发布 commit_seq
                        W->>T: Committing -> Committed，释放终态资源
                        T-->>C: Committed
                    end
                end
            end
        end
    end
```

事务完整状态集是 `Active`、`Committing`、`Committed`、`RolledBack` 和 `Failed`。Commit 与 Rollback 必须竞争同一个原子状态转换：Commit 只能以 `Active -> Committing` 取得所有权，Rollback 只能执行 `Active -> RolledBack`；只能有一个胜者，已回滚事务绝不能随后提交。30 秒绝对租期从 Begin 起按单调时钟计算，只回收 `Active`，不能取消 `Committing`。`Committed`、`RolledBack` 和 `Failed` 是终态，首次进入终态时释放 Snapshot、WriteSet 等资源。

这是 Snapshot Isolation，不是 Serializable。它阻止同一 Key 的并发写导致 Lost Update，但允许 Write Skew。

## 11. 共享状态与锁

| 状态 | 所有者或同步原语 | 约束 |
|---|---|---|
| DB 生命周期根 | `Arc<DbInner>` | 由 Handle、Iterator、Snapshot、Worker 持有 |
| WAL、Sequence 分配 | 单 Writer | 不设置额外 Mutex |
| 可见序号 | `AtomicU64` | Writer Release，Reader Acquire |
| SuperVersion | 首版 `RwLock<Arc<_>>` | 锁内只 Clone Arc；后续可换 ArcSwap |
| Mutable MemTable | `Arc<RwLock<BTreeMap<...>>>` | 单 Writer、并发 Reader |
| Immutable MemTable | 冻结后的 `Arc` | 发布后永不修改 |
| Version/Manifest 安装 | `Mutex<InstallState>` | 串行化 Flush/Compaction 安装 |
| Snapshot Registry | `Mutex<BTreeMap<seq, count>>` | 捕获与注册原子完成 |
| Block Cache | 分片 `Mutex` + `Arc<Block>` | 持锁时不做文件 I/O |
| Lifecycle | `Mutex` + `Condvar` | Open/Closing/Closed 与活动调用计数 |
| Metrics | Relaxed Atomic | 绝不参与正确性判断 |

```mermaid
flowchart LR
    W[Writer] --> I[InstallState Mutex]
    F[Flush Worker] --> I
    C[Compaction Worker] --> I
    I --> M[内部拥有的 Manifest Writer]
    API[Read API] --> MT[MemTable RwLock]
    API --> CA[Cache Shard Mutex]
    SNAP[Snapshot] --> SR[Snapshot Registry Mutex]
    CLOSE[Close] --> LIFE[Lifecycle Mutex]
    TXN[Transaction Mutex] -. 发送前解锁 .-> W
```

Lifecycle、Snapshot、Transaction、MemTable 和 Cache 锁都是叶锁，不互相嵌套。不能持锁 Join 线程。

## 12. 文件生命周期

```mermaid
stateDiagram-v2
    [*] --> Pending
    Pending --> Deleted: 构建或校验失败后清理
    Pending --> DurableUnreferenced: Sync File、Rename、Sync Directory
    DurableUnreferenced --> Live: Manifest Edit 已同步
    DurableUnreferenced --> Deleted: Recovery 证明是 Orphan
    Live --> Obsolete: 替换 Edit 已同步
    Obsolete --> Unreferenced: 所有 Arc Pin 已释放
    Unreferenced --> Deleted
```

Manifest 是 Live SSTable 的唯一权威来源，磁盘目录中存在文件不能证明文件是 Live。

## 13. 关闭流程

Close 停止接入和创建事务，等待已进入的调用完成，对 Writer 建立 Barrier 并同步 WAL，让正在执行的 Manifest Install 完成或安全放弃未引用输出，停止 Worker，在不持锁时 Join，只删除无引用的 Obsolete 文件，最后释放 DB LOCK。只要对应 WAL 被保留，就不要求 Flush Mutable MemTable。

## 14. 后续演进

第一版使用 Safe Rust、BTreeMap、同步 I/O、单 Writer、单 Flush Worker 和单 Compaction Worker，并且不使用 mmap。只有 Benchmark 证据表明确有需要时，才考虑 Arena Skip List、Group Commit、分片 Cache、ArcSwap、并行 Compaction 或 Compression。

`nebula-core` 始终使用 `#![forbid(unsafe_code)]`。若未来确有 Benchmark 证据需要 unsafe 或只读 SSTable mmap，必须先通过新的 ADR，并把实现集中到 `nebula-core` 之外独立、小型、可审计的 Crate，记录 Safety Invariant，再使用 Fuzz、Miri 等适用测试验证。
