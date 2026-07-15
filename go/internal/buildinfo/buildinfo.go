// Package buildinfo 暴露仓库构建身份，不依赖数据库或网络协议包。
package buildinfo

// ProjectName 返回项目名称。
func ProjectName() string {
	return "NebulaKV"
}

// Milestone 返回当前仓库状态实现的里程碑。
func Milestone() string {
	return "M0"
}
