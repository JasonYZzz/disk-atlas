# Disk Atlas

本地优先的 macOS 磁盘空间分析工具。选择一个文件夹，找出空间去向、比较两次扫描的变化，再按容量目标逐项复核清理建议。无需注册，无需联网，默认只读元数据。

**macOS 14+ · Apple Silicon 与 Intel · MIT**　[下载通用版](https://github.com/JasonYZzz/disk-atlas/releases/latest/download/Disk-Atlas-universal.zip) · [SHA-256 校验文件](https://github.com/JasonYZzz/disk-atlas/releases/latest/download/Disk-Atlas-universal.zip.sha256) · [版本记录](https://github.com/JasonYZzz/disk-atlas/releases)

![星图按目录层级显示空间占用，可通过列表进入较小的扇区](previews/Orbit.png)

## 安装和首次扫描

下载 ZIP 和同一版本的校验文件，在下载目录执行以下命令。解压后将 `Disk Atlas.app` 拖入「应用程序」。当前发行包使用本地 ad hoc 签名，未经过 Apple 公证。若 macOS 阻止打开，可以在本机从源码构建。

```bash
shasum -a 256 -c Disk-Atlas-universal.zip.sha256
```

1. 按 ⌘O 或拖入本地目录。建议从下载文件夹或工作项目开始。左下角「扫描范围」列出跳过项和读取限制。
2. 打开「文件浏览 → 全部文件」，按路径、类型、大小、修改时间和风险筛选。可保存一组条件。点击眼睛图标或在预览按钮获得焦点时按空格查看文件，⌘[ 返回上级目录。
3. 按 ⌘R 重扫同一范围，在「空间变化」中比较两次记录。需要追踪项目内部的增长时，勾选深层记录，再扫描两次。切换模式或改变排除范围会使用独立基线。
4. 打开「清理建议」，选择「再腾出」或「最终可用」，输入 GB 数。可比较最少项目、较小超额和避开下载缓存三种方案。打开文件夹详情可保留项目，防止加入清单。
5. 核对路径、修改时间和重建代价，退出相关应用，再确认移入系统废纸篓。清单在扫描完成后 15 分钟失效。前往「操作记录」按批次查看结果、尝试恢复或复测可用量。

**移入废纸篓后仍占空间。** 例如导出需要最终可用 40 GB，当前可用 15 GB，缺口为 25 GB。即使建议的缓存合计 18 GB，只要卷读数没变，实际缺口仍为 25 GB。其他进程写入、APFS 共享块、压缩和系统快照也可能影响读数。

## 四种视图

| macOS · 侧栏列表 | Switch · 每页五项，灰色条段表示其余占用 | 日蚀 · 光谱环与列表联动 |
| --- | --- | --- |
| [![macOS](previews/macOS.png)](previews/macOS.png) | [![Switch](previews/Switch.png)](previews/Switch.png) | [![日蚀](previews/Eclipse.png)](previews/Eclipse.png) |

星图为默认主题。右上角或偏好设置中可切换外观，当前路径和清单保持不变。旧像素森林偏好自动映射到 Switch。截图使用同一临时样本。

## 查重、导出与菜单栏

- **本地查重** 在「文件浏览」中单独授权。完全相同模式先按大小分组，再校验 SHA-256 和逐字节比对。跳过空文件、共享硬链接、受保护或不可读的内容。查重不会自动勾选文件，已识别的重复组需保留至少一份未变化的副本。
- **相似图片** 是只读实验，按缩略图特征分组，可能误判。单张上限 32 MiB，最多 4,096 个特征组。
- **导出摘要** 可预览匿名 JSON，不含文件名和路径。分享前仍需检查容量、分类和时间等信息。
- **低空间提示** 在偏好设置中打开菜单栏，扫描后选择监测当前卷和阈值。应用运行时每分钟检查可用空间。点击菜单项才扫描监测目录，关闭监测或菜单栏可停止轮询。

## 数据和操作边界

- 扫描只覆盖所选本地范围，不跟随目录内的链接，不跨卷，跳过特殊文件、部分系统目录和已识别的云端占位文件。硬链接首次遇到时计量，容量按分配块统计，使用十进制单位。扫描树驻留内存，大目录建议分批分析。
- 仅对符合特征、超过 30 天未修改且完整可读的部分 Next.js、SwiftPM、Xcode、npm 和 Homebrew 缓存提供规划。较小超额使用有限搜索。建议无法保证可重新下载或重新编译。旧视频、安装包和归档需手动核对，可能是唯一副本。
- 操作前重新检查身份和子树指纹。路径复核与移动之间仍有并发变化窗口，请避免处理正在写入的目录。应用不提权、不永久删除、不清空废纸篓。恢复时若原目录已变更、原位置有同名项目或废纸篓项目已丢失，恢复会停止。中断后请在 Finder 中确认。
- 偏好保存在 UserDefaults。SQLite 文件位于 `~/Library/Application Support/DiskAtlas/atlas.sqlite`，未额外加密。默认保存一级名称及容量，最多 5,000 项。深层模式保存相对路径，最多 15,000 项。父子项变化不能相加。部分扫描仅比较完整的共同项。
- 快照默认保留 30 天、数据上限 64 MB，调整后的限制在写入时应用。关闭记录不会清空已有数据。操作记录含完整路径，需单独移除。移除后会失去对应的应用内恢复入口。

## 从源码构建

使用 Xcode 16+ 或提供 Swift 6 和 Swift Testing 的 Command Line Tools。无需第三方依赖。

```bash
git clone https://github.com/JasonYZzz/disk-atlas.git
cd disk-atlas
Scripts/test.sh
Scripts/build.sh
Scripts/smoke.sh
open "dist/Disk Atlas.app"
```

`swift run DiskAtlas` 启动调试版。默认构建当前架构，`UNIVERSAL=1 Scripts/build.sh` 生成通用版 ZIP 及校验文件。可通过 `SIGN_IDENTITY` 指定签名身份。测试默认使用隔离目录，`ATLAS_TEST_TRASH=1 Scripts/test.sh` 会另用临时文件执行真实废纸篓往返。

## 只读 CLI 与可选 Codex 插件

```bash
swift run atlas scan "$HOME/Downloads" --json --goal-gb 5
swift run atlas scan "$PWD" --exclude "$PWD/.build" --available-gb 40 --json
```

`--goal-gb` 表示额外空间，`--available-gb` 表示最终可用量，二选一。CLI 不写快照、不读取应用偏好、不移动文件。默认隐藏名称和路径，`--paths` 会显示完整路径。JSON 中 `requiredBytes` 为目标缺口，`shortfallBytes` 为扣除候选后的估算差额。

将应用放入「应用程序」，在仓库根目录执行以下命令安装可选插件。插件仅调用只读 CLI，分享给模型的汇总会进入会话。

```bash
codex plugin marketplace add "$PWD"
codex plugin add disk-atlas@disk-atlas-local
```

## 反馈与许可

[反馈问题](https://github.com/JasonYZzz/disk-atlas/issues)时请附系统版本、芯片架构和可复现步骤，移除个人路径。欢迎提交包含测试结果的改动。项目采用 [MIT 许可](LICENSE)。设计参考 [Khazix Skills](https://github.com/KKKKhazix/khazix-skills) 和 [Mole](https://github.com/tw93/Mole)。
