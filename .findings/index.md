# vcmi 项目 Findings 索引

> 更新日期: 2026-09-09
> Agent 类型: zcode (ZCode CLI)

## 2026-09-08

| 日期 | Agent 类型 | Session ID | 主题 | 概述 | 文件 |
|------|-----------|-----------|------|------|------|
| 09-08 | zcode | sess_92bfda3d | VCMI 打包内置资源安装包（Mac/Win） | 打包"安装即用"版本：内置 lod/地图、启动直进游戏、禁更新检查。坑：VCMI 用户目录优先级高于内置资源，本机 `~/Library/Application Support/vcmi` 旧 mod（wake-of-gods 未打补丁，ACID_BREATH 在 1.8 已移除）导致 Mod loading failure 弹窗，属旧数据残留非安装包问题，清理即可 | findings-vcmi-bundled-installer.md |

## 2026-11-29

| 日期 | Agent 类型 | Session ID | 主题 | 概述 | 文件 |
|------|-----------|-----------|------|------|------|
| 11-29 | zcode | sess_92bfda3d | VCMI Android ready-to-play 打包排查 | Android 内置 H3 资源+直进地图列表：数据路径双层（内部/外部）、prepare_android() 解压钩子可直接扩展；关键坑=Android Qt 包的 androiddeployqt 只有 Linux 版，macOS 出不了 APK，须 Docker(linux/amd64) 构建；conan NDK 缓存缺二进制包用 android-64+NDK_PATH 绕行；VIDEO.VID 489M 过场剔除后 ~460MB 可侧载 | findings-vcmi-android-ready-to-play.md |

## 说明
- 本文件为 vcmi 项目 `.findings/` 首建，状态文件 `.state.json` 同步创建。
