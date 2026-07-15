# 测试策略

## 原则

测试强度随不变量风险增长。每次行为变更先写失败测试。持久化和并发功能必须覆盖故障边界，不能只测试 Happy Path。随机测试必须输出 Seed，保证问题可复现。

## 测试状态与执行证据

- **Planned Test（计划测试）**：路线图、设计或任务卡已经要求该测试，但测试代码可能尚不存在。
- **Written Test（已写测试）**：测试代码已经写入工作树，但尚未运行，或现有执行记录不能证明它在当前完整工作树上运行。
- **Executed Evidence（执行证据）**：命令已在真实工作树上执行，并有可审计记录绑定该次执行。只有记录的完整工作树与当前审查工作树匹配时，才能称为当前证据。

三种状态不得混称。测试代码存在不等于测试已经运行，历史退出码为 0 也不能证明当前工作树通过。完整模板与 Review 规则见 [AI 学习指南](../AI_LEARNING_GUIDE.md#53-测试证据模板)。

每条执行证据至少记录：完整 Commit SHA；执行前后的完整工作树指纹；精确工作目录与命令；数字退出码；通过、失败、跳过数量（工具未报告时如实记录）；随机 Seed 与命名故障点（不适用时明确写出）；所有未运行命令及原因。完整工作树指纹必须同时覆盖 staged、unstaged 和 untracked 内容，而不是只记录普通 Diff。执行前后指纹发生变化，或证据指纹与当前工作树不匹配时，该记录只能作为历史或不匹配证据，必须在稳定后的完整工作树上重跑，不能支持当前 Pass。

`scripts/worktree-fingerprint.sh` 是已实现的统一指纹入口，可从仓库任意子目录运行，并输出恰好一行 `nebula-worktree-v1 sha256=<64小写hex> object_format=<sha1或sha256> tree=<git tree id>`。脚本先安装退出和信号 trap，再在当前 shell 中为仓库外父目录设置 PID 与两次 `RANDOM` 组成的候选路径，用权限 `0700` 的原子 `mkdir` 有限重试；请求父目录无法创建时回退 `/tmp`。候选路径赋给 `TMP_ROOT` 时 `TMP_ROOT_OWNED=0`，只有 mkdir 成功后才置 1；cleanup 只删除 owned=1 的路径，碰撞失败则清空变量而不删除外部目录。创建后解析绝对路径期间，全局变量继续保留 owned raw 路径，解析成功才更新，因此该窗口收到 TERM 也能清理。若信号恰好落在 mkdir 已成功但 owned 尚未置 1 的极窄窗口，最多遗留本进程新目录，不会误删非本进程目录。脚本以仓库外空 index 开始，用 `git ls-files -z --cached --others --exclude-standard` 枚举最终非忽略路径并按 NUL record 排序去重；缺失的 tracked 路径表示删除并跳过。regular 文件的原始字节直接进入隔离 `git hash-object -w --stdin`，实际 executable mode 映射为 `100755`/`100644`；symlink 原始 target 映射为 `120000`。NUL-safe `mode SP object TAB path NUL` record 经隔离 `git update-index -z --index-info` 与 `write-tree` 形成 tree。全过程不传 `--path`/`--filters`、不执行 clean filter，也不把真实 objects 作为 alternate，因此 LF/CRLF 等原始字节差异和含冒号仓库路径都有确定语义。`sha256` 是版本、object format 与 tree id 组成的 NUL 分隔 canonical record 的 SHA-256；staged/unstaged 边界本身仍由 status 与 binary Diff 另行记录。

## 测试分层

1. 单元测试覆盖 Codec、Internal Key、WAL Frame、Block、Bloom Filter、Cache Policy、MVCC 可见性和事务状态。
2. 集成测试覆盖公共 API、Reopen、Flush、Compaction、Snapshot、Transaction、Client/Server 和并发 Close。
3. Golden Test 冻结 WAL、SSTable、Manifest 和协议编码。
4. Property Test 与 Fuzz Test 使用受限分配解析器，并将随机操作结果与参考模型比较。
5. Model-Based Test 随机生成 Put、Delete、Get、Scan、Batch、Snapshot、Transaction 和 Restart。
6. Recovery Test 在 WAL、SSTable、Manifest、Flush、Compaction 和事务提交的命名故障点注入错误，并区分文件内容持久与目录项持久。
7. 并发测试覆盖多读者、多写者、Flush、Compaction、Scan、事务冲突、Timeout、Disconnect 和 Shutdown 交错。
8. 兼容性测试使用新版本二进制打开已提交的旧格式 Fixture。

## 里程碑规则

Recovery Test 从 WAL 里程碑开始，MVCC 模型测试从 Snapshot 里程碑开始，Compaction 故障测试从 Compaction 里程碑开始。M16 用于扩大并自动化矩阵，不是第一次测试正确性的阶段。

M3 必须覆盖新 Segment 的 `O_CREAT|O_EXCL`、Header 写入/校验、文件同步后父目录同步、目录同步失败，以及“Segment 文件已同步但目录项未同步”的 OS/VM Crash 或掉电 Image。故障矩阵从提交 Frame 首字节 Append 后逐点注入到 `visible_seq` 发布前，验证所有可返回错误均为 `OutcomeUnknown`、当前进程不发布且 Fail Closed；另测最后活动 WAL 的不完整 EOF Frame 不贡献已接受 Sequence，而完整合法 Frame 会贡献恢复上界。

M4 必须验证单 Writer 的 Checked Sequence 分配、上限耗尽拒绝和进程内 Gap；还要用同一 Checked 公式测试 `estimated_memtable_bytes(batch)` 与 `approximate_memory_usage`，覆盖恰好 4 MiB、超过软目标、加法 Overflow、非空 Mutable 先 Freeze、超目标 Batch 使用专属 MemTable，并在提交后 Freeze。测试只能断言调度估算值，不能把它当成磁盘格式或 Allocator RSS。

## M0 测试

M0 只证明 Cargo Workspace 与 Go Module 能够构建和测试、核心禁止 unsafe、仓库报告正确的 M0 构建身份，以及文档结构和教程镜像没有已知漂移。存储行为尚不存在，因此 M0 不伪造存储引擎测试。

本地和 CI 都调用 `make check`，其中包含格式检查、将 warning 视为错误的 Clippy、Rust 测试、将 rustdoc warning 视为错误的文档构建、Go Vet、Go 测试、`docs-check` 和 `fingerprint-check`。文档检查只依赖 Bash 与 GNU userland（包括 `realpath -m`、`sort -z`、`find`、`cmp`、`tar` 与 `awk`）。工作树指纹生产命令依赖 Git、`mkdir`、`readlink`、`realpath`、`sort -z` 与 `sha256sum`，不依赖 `mktemp`；它的 fixture 回归测试自身还使用 `mktemp`、`find`、`stat` 和 `awk`。当前 Linux/Ubuntu 环境满足这些前提；检查不访问网络，也不拉取额外解析包。

`scripts/tests/check-docs_test.sh` 先要求排除 `.git`、`target` 等生成目录的干净临时仓库副本通过；这个正例同时覆盖不同字符/较短 fence 作为代码内容、行内代码、HTML 注释、转义文本与非链接 `](`。随后分别制造不存在的相对链接、未闭合 fence、非法 Mermaid 根声明和教程镜像末尾额外换行。每个负例既断言生产脚本非零，也断言对应诊断关键字，防止“任何失败都算通过”。第二个正例用仓库内、相对且以 `-` 开头的 `TMPDIR` 启动子测试，验证脚本规范化路径并回退到仓库外的 `/tmp`。临时目录由 `trap` 清理，测试不修改真实工作树。

`scripts/tests/worktree-fingerprint_test.sh` 只在仓库外临时 Git fixture 中操作。成功场景验证未变化重复运行稳定，tracked unstaged、staged、含空格和换行文件名的 untracked、可执行 mode、符号链接目标、tracked 删除和 raw LF/CRLF 都会改变指纹，ignored 文件不会改变指纹，从子目录与仓库根、含冒号仓库路径调用结果稳定；配置为常量输出且写外部 counter 的成功 clean filter 不执行，也不能让不同原始字节碰撞。另一成功路径用 Git wrapper 记录全部生产 Git 调用，并在发现 `git add`、`hash-object --filters`/`--path` 或非空 `GIT_ALTERNATE_OBJECT_DIRECTORIES` 时立即失败，直接防止旧算法回归。独立的 unborn SHA-1 fixture 与有 HEAD 的 SHA-256 fixture 分别验证 `object_format`、tree id 长度、NUL 分隔 canonical digest 与重复稳定性。每次成功调用前后都比较真实 index、objects 清单与内容，并用测试自身的 NUL-safe record 哈希完整 worktree：覆盖 `.git` 外路径、类型、mode、regular 内容和 symlink target；`git status --short --untracked-files=all -z` 的原始字节另行哈希并断言不变。

错误与清理场景覆盖额外参数、非 Git 目录、PATH 中的 Git wrapper 使 `hash-object` 失败、wrapper 在 `hash-object` 阶段向父脚本发送 TERM、`realpath` wrapper 在临时目录创建成功但绝对路径尚未接收时发送 TERM，以及 `mkdir` wrapper 创建带外部 marker 的碰撞目录后发送 TERM 并返回失败。前三类必须非零并包含对应中文诊断；hash-object 失败的专用 `TMPDIR` 必须为空。前两个 TERM 清理场景都必须返回 143 且专用 `TMPDIR` 不得残留；realpath 场景专门防止命令替换隔离全局临时目录所有权。mkdir 碰撞场景同样断言 143，但要求生产脚本保留外部 marker，再由测试自行删除 fixture，证明 owned=0 时不会误删。错误 fixture 的完整仓库状态同样在调用前后独立哈希。当前总计 25 个断言场景：22 次成功调用和 6 个错误/清理场景。

## 教程镜像同步规则

教程因教学要求需要嵌入完整源码或配置时，真实文件仍是唯一实现来源。修改被镜像的文件必须在同一变更中更新对应教程代码块。M0 自动检查 18 个精确 `### \`path\`` 标题后的 fenced 镜像，包括 Toolchain、Workspace、Rust/Go 骨架、Makefile、CI、两个文档脚本和两个工作树指纹脚本；抽取结果写入临时文件后用 `cmp` 逐字节比较，因此最后换行和多余空行也会触发失败。

Markdown 检查识别反引号与波浪号 fence；只有字符相同且长度不短于开启 fence 的行才会关闭代码块，其他 fence-like 行属于代码内容。链接检查忽略 fence、行内代码、HTML 注释和反斜杠转义。当前 inline 链接解析范围是非嵌套括号目标、`path#fragment` 和 `<path with spaces>`；复杂嵌套括号不在 M0 范围，带空格路径必须使用尖括号。相对链接经 `realpath` 解析后不得逃出仓库。

Mermaid 检查只验证代码块非空，且第一条非空、非 `%%` 注释行使用 `flowchart`/`graph`、`sequenceDiagram`、`stateDiagram` 或 `stateDiagram-v2` 根声明。它不执行真实 Mermaid 渲染，因而不能发现完整语法、版本差异或布局问题；真实渲染是 M0 的明确残余风险。
