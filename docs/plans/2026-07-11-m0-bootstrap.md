# NebulaKV M0 项目启动实施记录

> 本文件记录 M0 的实施清单与验收结果，供后续里程碑复盘。它不是当前里程碑状态；当前事实以 `docs/PROJECT_STATE.md` 为准。

**目标：** 建立有文档、有测试、依赖最少的 NebulaKV M0 Monorepo 基线，不实现数据库业务行为。

**架构：** 仓库只包含一个最小安全 Rust Crate 和一个最小 Go Package，用于验证两套工具链。设计文档与 ADR 定义后续里程碑必须实现的契约和不变量。存储、RPC 与事务模块延迟到首次实现时创建。

**技术栈：** Rust 1.97.0、Cargo Workspace、Go 1.26.1、GNU Make、GitHub Actions、Markdown/Mermaid。

---

### 任务 1：初始化仓库策略

**文件：** `.gitignore`、`LICENSE`、`rust-toolchain.toml`、`rustfmt.toml`

- [x] 初始化 Git 并把分支命名为 `main`。
- [x] 加入 Apache-2.0 许可证、生成文件忽略规则、固定 Rust 工具链与格式规则。
- [x] 运行 `git status --short --branch`，确认只有 M0 文件。

### 任务 2：用 TDD 建立最小 Rust/Go 基线

**文件：** `Cargo.toml`、`crates/nebula-core/**`、`go/go.mod`、`go/internal/buildinfo/**`

- [x] 先写 Rust 与 Go 构建身份测试，要求项目名为 `NebulaKV`、里程碑为 `M0`。
- [x] 运行 `cargo test --workspace` 和 `cd go && go test ./...`，确认因实现缺失而失败。
- [x] 加入只满足测试的最小实现；Rust Core 使用 `#![forbid(unsafe_code)]`。
- [x] 重新运行两组测试，确认进入 Green 状态。

### 任务 3：记录架构与技术决策

**文件：** `README.md`、`docs/PROJECT_STATE.md`、`docs/roadmap.md`、`docs/design/**`、`docs/adr/**`、`docs/tutorial/00-project-bootstrap.md`

- [x] 记录 M0-M25 路线图、模块职责、核心流程、API、故障模型、兼容性策略和测试策略。
- [x] ADR-0001 至 ADR-0010 标为 Accepted；Raft 策略在 M18 复审前标为 Proposed。
- [x] 检查项目根目录、版本、Scan 边界、尺寸限制、隔离级别、默认 Durability、unsafe 策略和里程碑状态在所有文档中一致。
- [x] 面向开发者的文档、注释和测试说明优先使用中文。

### 任务 4：建立可重复验证入口

**文件：** `Makefile`、`.github/workflows/ci.yml`

- [x] `check` 运行格式检查、`-D warnings` Clippy、Rust 测试、`-D warnings` Rustdoc、Go Vet 和 Go Test；`fmt` 负责格式化。
- [x] CI 安装固定 Rust Component 和 Go 1.26.1，然后调用同一个 `make check`。
- [x] 运行完整 `make check`，读取退出码与完整输出。
- [x] 运行 `git status --short` 和 `rg --files | sort`，确认没有 Put/Get、WAL、SSTable、Server、SDK、Benchmark 或 Raft 实现。

### 任务 5：文档自检与最终验收

**文件：** `scripts/check-docs.sh`、`Makefile`、`docs/tutorial/00-project-bootstrap.md`、M0 文档

- [x] 创建 `scripts/check-docs.sh`，自动核对教程镜像与真实 M0 源码、测试和配置逐字一致，并覆盖文件末尾 EOF。
- [x] 把文档自检接入 `make check`，确认教程镜像在最后一行和 EOF 处也不会漂移。
- [x] 在全部 M0 修改完成后重新运行完整 `make check`，读取退出码与完整输出。
- [x] 独立审查 M0 范围、契约、目录和验证结果，再交由用户最终验收；本任务完成前不得进入 M1。
