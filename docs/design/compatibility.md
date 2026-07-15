# 兼容性策略

## 开发阶段策略

M0 至 M16 使用开发期文件格式和协议格式。里程碑可以修改格式，但必须同时提供修改原因、迁移或清库重建说明、更新后的 ADR、测试和 `docs/PROJECT_STATE.md`。

M17 的单机版 v0.1 是兼容性承诺起点。届时为每种持久化格式冻结 Golden Fixture，并明确能够读取哪些旧版本。M17 之前不承诺任意向后兼容。

## 持久化格式规则

每种持久化文件都有 Magic Number、显式格式版本、固定字节序、受限长度字段和 Checksum。禁止把 Rust 内存布局、`usize`、原生枚举或不稳定通用序列化格式直接写入磁盘。

迁移成本最高的字段包括 User Key Comparator、Internal Key 编码、Sequence 语义、Value Type 编码、Checksum 覆盖范围、Bloom Hash 策略和 Manifest Edit Schema。修改这些内容必须提升格式版本并提供显式迁移路径。

## 协议规则

第一版网络包名为 `nebulakv.v1`。Protobuf Field Number 永不复用；删除的编号和名称必须 `reserved`。新增可选字段必须具有向后兼容的默认语义。破坏兼容性的行为需要新的 package version。

稳定的应用错误码和面向人的错误消息分离。客户端不能通过匹配错误文本推断行为。

## 工具链兼容性

M0 通过 Rust 官方 Channel Metadata 查询并固定 Rust 1.97.0，本地和 CI 使用相同精确版本。升级工具链必须运行全量验证，并更新 PROJECT_STATE。

Go Module 声明 Go 1.26.1，即本地实际验证版本。M13 引入网络层时，再固定 Protobuf 生成代码及生成器版本。
