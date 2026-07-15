# ADR-0007：同步 I/O、不使用 mmap、核心禁止 unsafe

## 状态

Accepted

## 背景

Regular File 的 Async I/O、mmap 和 unsafe 数据结构都可能提升特定负载性能，但会增加取消、截断、SIGBUS、映射生命周期和平台差异。

## 决策

存储核心首版使用清晰的同步 File I/O 和 `fdatasync`；异步网络层通过有界 Blocking Pool 调用核心。WAL 与 SSTable 首版都不使用 mmap。`nebula-core` 使用 `#![forbid(unsafe_code)]`。

## 替代方案

- Tokio File：底层通常仍使用阻塞池，不能自动获得真正异步磁盘语义。
- io_uring：高性能潜力大，但平台相关且增加状态机复杂度。
- mmap SSTable：减少复制，但需要处理截断、删除和 Mapping Pin。
- 自研 unsafe 结构：可优化布局，但安全证明成本高。

## 选择理由

同步 I/O 最容易审计持久化顺序。显式读取和 Block Cache 已足以完成教学版并测量真实瓶颈。

## 正面影响

- 崩溃一致性边界清晰。
- 核心可以通过编译门禁禁止自有 unsafe。
- 平台行为和资源释放更容易测试。

## 负面影响

- 高并发磁盘读取可能受到阻塞线程池限制。
- 可能比 mmap 多一次复制。

## 风险

在 Tokio Worker 上直接执行阻塞存储操作会造成线程饥饿；第三方依赖内部的 unsafe 仍需审计。

## 后续工作

M15 用 Profile 证明瓶颈后再评估 io_uring 或只读 SSTable mmap；任何 unsafe 都放入独立小 Crate 并记录 Safety Invariant。
