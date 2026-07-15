# ADR-0010：gRPC/Protobuf v1 网络协议

## 状态

Accepted

## 背景

Rust 服务端与 Go 客户端需要跨语言协议、流式 Scan、Deadline、错误映射和长期演进规则。自定义 TCP 会把大量时间投入 Frame、多路复用和流控。

## 决策

第一版使用 gRPC/Protobuf，Package 为 `nebulakv.v1`。Key/Value 使用 Bytes，Get 显式返回 Found，Scan 使用 Server Streaming。HTTP 只提供 Health/Metrics。Field Number 永不复用。服务端限制消息、流、事务和阻塞任务资源。写入和 Commit 不透明重试。

## 替代方案

- 自定义 TCP Binary：教学价值高、性能可控，但需要自研 Framing、多路复用、取消与版本演进。
- HTTP/JSON：调试简单，但二进制 Value 需要 Base64，流式事务语义较弱。
- RESP 风格：工具生态好，但容易制造兼容 Redis 的错误预期。

## 选择理由

gRPC 提供成熟跨语言生成、HTTP/2 多路复用、Deadline 和流式响应，使项目能把主要精力投入存储正确性，同时仍然教授协议兼容和错误模型。

## 正面影响

- Rust/Go 类型一致。
- Stream Scan、取消和 Deadline 有标准支持。
- Package/Field Number 提供明确演进规则。

## 负面影响

- 引入 Tokio、Tonic、Prost 和 HTTP/2 复杂度。
- Wire Debug 不如 JSON 直观。

## 风险

在 Async Runtime 上直接运行阻塞 Core、慢 Consumer 长期固定 Snapshot，或错误重试 Commit 都会造成严重问题。

## 后续工作

M13 冻结 Schema、Error Detail、Flow Control 和 Graceful Shutdown；M14 验证 Go Context、连接释放与 `OutcomeUnknown`。
