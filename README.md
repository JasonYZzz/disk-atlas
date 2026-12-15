# Disk Atlas

本机磁盘空间分析与整理工具。使用 SwiftUI、AppKit 和 SQLite。可离线使用，无需账号、模型或第三方服务。

**macOS 14+ · Swift 6 工具链 · MIT · 0.1.0 预览版**

![三种主题的设计原型](previews/compare.png)

上图为设计原型。原生应用从你选定的目录开始，星图展示该目录的真实层级和分配空间。可在右上角切换星图、macOS 和像素森林三个主题。

## 从源码启动

安装 Xcode 16 或更新版本，或带 Swift 6 和 Swift Testing 的 Command Line Tools。无需第三方包。

```bash
git clone https://github.com/JasonYZzz/disk-atlas.git
cd disk-atlas
Scripts/test.sh
Scripts/build.sh
open "dist/Disk Atlas.app"
```

构建脚本按当前架构生成应用与 ZIP，默认使用本地 ad hoc 签名。可用 `SIGN_IDENTITY` 指定自己的签名身份。脚本不会提交公证。打包的 CLI 位于应用内的 `Contents/MacOS/atlas`。调试时可直接 `swift run DiskAtlas`。

## 如何使用

1. 按 ⌘O、拖入文件夹，或选择扫描下载目录。不会自动扫描整机。⌘, 打开偏好设置，可排除目录、关闭快照或启用菜单栏图标。
2. 在星图悬停读数，点圆环或列表进入目录。小扇区可通过列表访问。文件浏览支持排序、筛选和 Finder 定位。大文件页显示全范围前 200 个文件，各类型最多列出 50 个。
3. 再次扫描同一范围后，打开空间变化查看一级目录增量、同层改名、新增及消失的项目。相同标识下的移动只在一级条目之间识别。变更排除目录后需要重建比较基线。
4. 在清理建议中输入容量目标，先看预计候选体积与差额。检查每项的路径、用途和修改日期。文件只是长期未修改，并不代表它不再使用。
5. 主动勾选、确认退出相关应用，再复核清单。成功的项目移入系统废纸篓。**废纸篓中的文件仍占用磁盘空间。** 在操作记录中可以尝试恢复。原位置有同名文件、原目录已替换或废纸篓项目已清空时，恢复会停止。移除记录会失去应用内的恢复入口。

## 数据和限制

- 仅扫描本机所选范围，默认不读文件正文。跳过目录内链接、特殊文件、其他卷、部分系统目录、已识别的云占位文件。根目录下的独立挂载点可能需单独选择。未读项目在扫描范围中计数，最多列出前 200 条。尊重 macOS 权限，不主动申请管理员权限。
- 占用根据文件分配块统计，按十进制显示。硬链接仅在第一个遇到的路径计量，稀疏文件的逻辑长度单独显示。不含文件系统目录开销。APFS 共享块、快照、压缩和其他进程的写入会影响实际变化。
- 自动规划只考虑符合特征、超过 30 天未修改且完整可读的构建或下载缓存。规则覆盖部分 Next.js、SwiftPM、Xcode、npm 和 Homebrew 目录。包含链接、数据库、未知权限等情况时保守跳过，可能没有候选。旧安装包、归档或视频需手选。规则只检查元数据和目录特征，无法证明可重建、检测全部占用进程或确认备份。算法先最小化项目数，再在有界搜索内减少超额。
- 计划在扫描后 15 分钟内有效。移动前核对目录和对象身份、修改时间及子树指纹。系统按路径执行移动，复核和操作之间存在极短的并发变更窗口。避免在多人可写或持续变化的目录中清理。无永久删除、清空废纸篓和自动重试逻辑。中断的条目需在 Finder 人工核实。
- 设置保存在 UserDefaults。SQLite 位于 `~/Library/Application Support/DiskAtlas/atlas.sqlite`，未额外加密。默认快照记录一级名称及容量，最多 5,000 项，每次开启应用和写快照时清理超过 30 天的数据。界面读取最近 32 次。关闭快照不自动清除既有记录。移动及恢复记录包含完整路径，需单独移除。
- 扫描树驻留内存，规模随文件数量增长。建议先选择项目、下载或缓存目录。未完成百万文件、跨机、多卷恢复、VoiceOver 与全部 macOS 版本验收。

## 只读 CLI

```bash
swift run atlas scan "$HOME/Downloads" --json --goal-gb 5
.build/debug/atlas scan "$PWD" --exclude "$PWD/.build" --paths
```

默认输出匿名编号、文件计数、占用和分类汇总。`--paths` 会显示完整路径。CLI 不保存快照，不执行文件移动。传给模型的汇总数据会进入对话上下文。

## 可选 Codex 插件

不影响应用独立运行。将构建的应用放到 /Applications，或明确提供本地构建路径。在仓库根目录执行以下命令安装本地插件。

```bash
codex plugin marketplace add "$PWD"
codex plugin add disk-atlas@disk-atlas-local
```

在新对话中请求 Disk Atlas 分析指定目录。插件仅引导调用只读 CLI，文件操作由本机界面复核。不同 Codex 版本和组织策略可能限制插件安装。

## 开发与测试

- `Sources/AtlasCore` 包含扫描、分类、规划、SQLite 快照与操作记录。
- `Sources/DiskAtlas` 包含 AppKit 生命周期、SwiftUI 窗口和 Canvas 可视化。
- `Sources/AtlasCLI` 和 `Integrations/codex` 提供可选接口。
- `Scripts/test.sh` 使用隔离目录验证计算、失效、冲突、部分失败和恢复。设置 `ATLAS_TEST_TRASH=1` 会额外对新建的临时文件执行一次真实的系统废纸篓往返测试。
- `Scripts/smoke.sh` 在打包后验证 CLI。Debug 构建支持 `--visual-test 样本目录 已存在的截图目录`，输出 0.png 至 7.png，请使用空的输出目录。窗口截图会显示所选路径和磁盘容量。
- [设计决策](决策记录.md) · [设计期方案与性能目标](技术方案.md) · [模拟数据原型](index.html)

## 许可

沿用 [MIT](LICENSE)。设计期 HTML 内嵌 Lucide 许可。应用使用系统图标和独立绘制的图形。设计参考 [Khazix Skills](https://github.com/KKKKhazix/khazix-skills) 与 [Mole](https://github.com/tw93/Mole)。
