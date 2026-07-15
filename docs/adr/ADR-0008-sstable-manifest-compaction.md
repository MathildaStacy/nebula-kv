# ADR-0008：SSTable、Manifest 与简化 Leveled Compaction

## 状态

Accepted

## 背景

LSM 需要稳定的不可变文件格式、原子元数据安装和能够控制读放大的 Compaction。三者共享文件生命周期和崩溃边界。

## 决策

SSTable 使用约 4 KiB Data Block、Prefix Compression、Restart Interval 16、Index、Filter、Properties、Metaindex、固定 Footer、Magic、Version 和 CRC32C。Manifest 使用追加式带 CRC VersionEdit 与 CURRENT，周期性写完整 Snapshot。Compaction 使用简化 Leveled：L0 可重叠，L1+ 按 User Key Range 不重叠；第一版各一个 Flush/Compaction Worker。

## 替代方案

- 全键 Block：简单但空间开销大。
- 全量 JSON Manifest + Rename：易读，但日志历史和扩展能力弱。
- Size-Tiered：写放大低，但读放大与空间放大高。
- 完整工业 Leveled Picker：效果好，但超出首版范围。

## 选择理由

Restart Point 是压缩率与随机 Seek 的合理平衡；追加 VersionEdit 能表达一次原子安装；简化 Leveled 适合点查目标且可教学。

## 正面影响

- 文件可以独立校验和版本检查。
- Manifest 明确成为 Live File 权威。
- L1+ 不重叠降低 Point Get 的文件数。

## 负面影响

- Leveled Compaction 写放大较高。
- Manifest Rollover 和文件 GC 增加恢复复杂度。

## 风险

Manifest Sync 前删除输入、漏选 Overlap、在同一 User Key 中间切文件或错误 GC Tombstone 都会造成数据丢失。

## 后续工作

M5-M7 分别冻结 Block/SSTable/Manifest；M11 在 Snapshot 完成后实现 Compaction 和保守 GC。
