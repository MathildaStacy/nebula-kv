# NebulaKV

NebulaKV 是一个正确性优先的教学型键值数据库：使用 Rust 实现存储引擎与服务端，使用 Go 实现客户端 SDK 和运维工具。项目严格按可独立验证的里程碑推进。

## 当前状态

**M0 实现范围完成，本地发布门禁已通过；M1 尚未开始。** M0 只包含构建骨架、架构决策、行为契约、验证工具与骨架测试，尚未实现数据库。提交绑定的当前 `Verified` 状态以 [`main` 最新 GitHub Actions](https://github.com/MathildaStacy/nebula-kv/actions) 结果为准；项目事实基线见 [PROJECT_STATE.md](docs/PROJECT_STATE.md)。

## 开始学习

README 只提供导览，不是实现状态事实源。首次需要理解学习方法时，可以先浏览 [AI 学习指南](docs/AI_LEARNING_GUIDE.md)；进入事实核对后，固定顺序是 [PROJECT_STATE](docs/PROJECT_STATE.md) -> [roadmap](docs/roadmap.md) 全局规则与当前里程碑行 -> 当前里程碑教程（M0 对应 [第 0 章](docs/tutorial/00-project-bootstrap.md)）-> 受影响的 [design](docs/design/) 与相关 [ADR](docs/adr/README.md) -> `git status --short --untracked-files=all` 与未跟踪文件清单 -> 从 AI 学习指南选择当前任务对应的提示词。后续每次学习或开发都按这一顺序重新确认事实，不能把路线图或已接受的设计当成已经实现的功能。

[M1-M25 里程碑教学提示词库](docs/MILESTONE_PROMPTS.md) 是进入对应里程碑后的可复制学习入口。只有 PROJECT_STATE 的 Gate 明确允许准备当前里程碑时，才能复制该里程碑的专用启动提示词；提示词存在不表示功能已经实现或验证。当前仍处于 M0、M1 尚未开始，因此现在先完成 AI 学习指南第 7 节第 1 轮及 M0 确认、状态同步和提交绑定 CI；PROJECT_STATE 允许准备 M1 后，可二选一使用 M1 专用提示词或直接逐轮使用第 2 至第 5 轮提示词。M1 专用提示词统一编排第 2 至第 5 轮，只能复用同一任务卡、开发分支和证据链；第 5 轮完成后生成独立验收交接包并停止；第 6 轮必须交给全新、未参与前序工作的独立验收会话；不得并行启动第二条流程。直接逐轮入口同样受这条规则约束。

当前暂不接受 M1 之前的范围外功能贡献。Issue 可用于学习问题和文档反馈；M1 只有在按学习指南完成准备并通过明确门禁后才能启动。M1 起使用独立开发分支和 Pull Request，里程碑验收与用户确认前禁止合并。

## 项目范围

单机版将基于 LSM-Tree，实现 WAL 与恢复、MemTable、SSTable、Manifest、Iterator、Bloom Filter、Block Cache、Compaction、Snapshot、MVCC、Snapshot Isolation 事务、Rust gRPC 服务端，以及 Go SDK 和 CLI。

多副本版是独立的第二阶段。ADR-0011 当前仍为 Proposed，只推荐“成熟 Rust Raft 库 + 单 Raft Group”作为候选方向，具体方案必须在 M18 复审后才能成为最终决策。当前不包含 SQL、分片、分布式事务、权限、多租户、对象存储，也不宣称达到生产认证标准。

## 目录职责

- `crates/nebula-core`：安全 Rust 存储内核；M0 只暴露构建身份。
- `go/internal/buildinfo`：Go 工具链骨架验证包。
- `docs/design`：架构、API 契约、故障模型、兼容性和测试策略。
- `docs/adr`：架构决策记录。
- `docs/tutorial`：按里程碑编写的中文教程。
- `scripts`：无网络、轻依赖的文档自检、版本化完整工作树指纹工具及其仓库外临时 fixture 回归测试。

目录在首次真正使用时才创建。M0 不创建服务端、协议、SDK、压测、testkit 或管理工具的空目录。

## 环境要求

- Linux 本地文件系统。恢复设计依赖操作系统正确实现 `fdatasync`、`fsync`、原子 `rename` 和目录 `fsync`。
- Rust 1.97.0，并安装 `rustfmt` 和 `clippy`。
- Go 1.26.1。
- GNU Make。
- Git、Bash 及 Ubuntu/Linux 基础工具：`awk`、`find`、`sort`、`readlink`、`realpath`、`cmp`、`tar`、`mktemp`、`sha256sum` 等。

Rust 1.97.0 是通过 Rust 官方 Channel Metadata 查询到的 2026-07 当前 Stable，本地与 CI 使用相同精确版本。

## 验证

运行全部 M0 检查：

```bash
make check
```

只运行文档结构、相对链接和教程镜像检查：

```bash
make docs-check
```

文档检查不访问网络、不需要 Python、Node、浏览器或第三方 Markdown 包。运行环境需要 Bash 和 GNU userland（包括 `realpath -m`、`sort -z`、`find`、`cmp`、`tar` 与 `awk`），当前 Linux/Ubuntu 开发与 CI 环境满足该前提。Mermaid 只检查非空代码块和受支持的根声明，不执行真实渲染；图形语法和布局仍需人工审查。

生成当前仓库的版本化完整工作树指纹，或只运行它的隔离回归测试：

```bash
./scripts/worktree-fingerprint.sh
make fingerprint-check
```

生产命令可从仓库任意子目录运行，输出恰好一行 `nebula-worktree-v1 sha256=<64小写hex> object_format=<sha1或sha256> tree=<git tree id>`。其中 `tree` 由最终非忽略 tracked/untracked 路径的实际 mode、符号链接目标和原始文件字节构成；LF/CRLF 等原始字节差异会改变指纹，Git attributes/clean filter 不会参与或执行。`sha256` 是版本、Git object format 与 tree id 组成的 NUL 分隔 canonical record 的 SHA-256。生产脚本不依赖 `mktemp`：它在仓库外父目录中以 PID 和两次 `RANDOM` 组成有限重试候选，用权限 `0700` 的原子 `mkdir` 取得所有权，并在请求父目录不可用时回退 `/tmp`。显式 owned 状态保证 cleanup 只删除本进程确认创建成功的目录，碰撞失败或相应信号窗口不会误删既有路径。计算只写该临时目录中的隔离 index 和 object database，不修改真实 index、工作树或 Git objects；staged/unstaged 边界由证据中的 status 与 Diff 另行记录。

格式化 Rust 和 Go 源码：

```bash
make fmt
```

完整路线图见 [docs/roadmap.md](docs/roadmap.md)。路线图描述计划，不表示对应里程碑已经开始或实现。

## 文档语言

面向开发者的文档、教程、注释和测试说明优先使用中文；代码标识符、命令、协议字段、标准术语和许可证原文保留其必要的英文形式。

## 许可证

Apache License 2.0，详见 [LICENSE](LICENSE)。
