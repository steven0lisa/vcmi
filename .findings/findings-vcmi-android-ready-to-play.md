# VCMI Android ready-to-play 打包排查

## 基础信息
- 分支：`feature/ready-to-play-android`（从 `feature/ready-to-play` 迁出，保留桌面 dmg 改动）
- 排查时 HEAD：`2f1437a30`（2026-11-29）
- 关联文件：`CMakeLists.txt`、`launcher/CMakeLists.txt`、`launcher/main.cpp`、`launcher/prepare_android.cpp`、`clientapp/EntryPoint.cpp`、`packaging/ready-to-play/prepare_android_assets.sh`

## 核心发现

1. **Android 数据路径双层**：`VCMIDirsAndroid::dataPaths()` = `[Context.getFilesDir()/vcmi-data (内部), <external-files>/vcmi-data (外部)]`，外部用户目录优先级更高（后加入的 loader 胜出）。内部目录是只读 base，正适合放内置资源。
2. **已有首次启动钩子**：`launcher/prepare_android.cpp` 的 `prepareAndroid()` 在 `justLaunched` 时把 qrc 里的 `:/config`、`:/Mods`、`:/scripts` 解压到内部数据根——可直接扩展用来解压 H3 资源。
3. **宿主工具坑（macOS 上构建 Android 的拦路虎）**：conan 预构建的 Android Qt 包里 `moc/rcc/uic/lrelease/androiddeployqt` 都是 **Linux x86-64 ELF**（上游 CI 在 ubuntu runner 上构建）。macOS 上：
   - moc/rcc/uic/lrelease 可用 macOS Qt 包的对应工具替换（host 工具与目标 ABI 无关；uic 需把 mac Qt 的 libQt5*.dylib 软链到 Android Qt 的 lib/ 供 rpath 找库）。
   - **`androiddeployqt` 没有 macOS 版本**，无法替换 → **macOS 上无法出 APK**，必须在 Linux/Docker 里构建（仓库自带 `docker/BuildAndroid-aarch64.dockerfile`）。
4. **Docker 构建需用 `--platform linux/amd64`**：默认按宿主 arm64 拉 ubuntu 镜像，apt 走 ports.ubuntu.com 极慢（500s+ 超时）；amd64 镜像走官方源快。
5. **conan NDK 缓存坑**：预构建 txz 里 `android-ndk/r29` 只有 recipe（e 目录）没有二进制包（p 目录空），`conan install` 会卡在下载/断言失败。绕行：用 `android-64` profile（无 tool_requires NDK）+ `--conf tools.android:ndk_path=<本地NDK>`。
6. **资源体积**：完整 h3data ~950MB（Data 750M 含 VIDEO.VID 489M 纯过场动画）。精简版 `h3data-android/` 剔除 VIDEO.VID 后 ~460MB，侧载 APK 可行；Google Play 上架需要 Play Asset Delivery/OBB（仓库无 OBB 支持）。

## 实现要点（已落地代码）
- `prepare_android_assets.sh`：从 h3data 生成精简资源（剔除 VIDEO.VID，含 WoG ACID_BREATH 补丁 + ready-to-play config），输出 `h3data-android/`（gitignore）。
- `launcher/CMakeLists.txt`：`ENABLE_BUNDLED_H3DATA` 时 `generate_binary_resource("h3data", ...)` 生成 `:/h3data/*` qrc，定义 `READY_TO_PLAY_BUNDLED=1`。
- `prepare_android.cpp`：首次启动解压 `h3data/{Data,Maps,Mp3,Mods,config}` 到内部数据根，marker 文件 `.ready-to-play-data` 防重复。
- `launcher/main.cpp`：READY_TO_PLAY 时 `QTimer::singleShot(0, startGame)` 跳过配置向导。
- `clientapp/EntryPoint.cpp`：READY_TO_PLAY 时 `CMainMenu::openLobby(ESelectionScreen::newGame,...)` 直进单人地图列表。
- 用户外部数据目录优先级高于内置，从旧版本升级时需清理 `Android/data/is.xyz.vcmi/files/vcmi-data`（与桌面版同类坑）。

## 验证结果（已通过）
- 产物：`out/android-dist/VCMI-ReadyToPlay-Android-arm64.apk`（669MB，v1/v2 签名有效，3297+ zip 条目、2869 个 assets、32 个 arm64 so 含 libc++_shared）
- 模拟器（pinyin_verify / Android 11 API 30）真机验证：安装后首启自动Launcher→VcmiSDLActivity，截图确认**直接进入单人新游戏地图列表**（"Select a Scenario to Play"，地图列表+右侧详情），完全跳过配置向导和游戏主菜单，所有内置 mod 加载成功。
- 关键收尾坑：Docker 编出的 jniLibs 里第三方 so 是指向 `/root/.conan2` 的符号链接，宿主机 Gradle 打包时会跳过 → 必须批量替换为宿主机 conan 缓存里的真实 aarch64 so（含 libc++_shared.so，否则运行时 UnsatisfiedLinkError）；AGP 增量缓存损坏时删 `vcmi-app/build/intermediates` 重编。

## 待续
- Docker 镜像构建 → APK 产出 → 模拟器（pinyin_verify / API 30，API 36 AVD 缺 kernel 不可用）验证首启直进地图列表。

## 追加：Docker 构建实战坑（同日）

1. **rcc 段错误**：qrc 方案把 ~460MB H3 数据生成 C++ 数组时 rcc 段错误崩溃 → 已改为 Gradle assets + Java `BundledAssets.java` 复制方案（见提交 e994bc108）。
2. **Gradle 依赖网络**：容器 bridge 网络访问 dl.google.com 超时；`--network host` 可直连（宿主机 curl dl.google.com 200），但用 host 网络时容器在 Gradle 长任务后反复 `unexpected EOF` 崩溃。折中：先用 host 网络把依赖缓存进 `.gradle-cache`（~400MB），之后切 bridge 网络离线跑。
3. **Gradle wrapper 下载**：容器内 gradle-8.13-bin.zip 下载极慢/超时 → 宿主机用代理下好 131MB zip，放到 `.gradle-cache/wrapper/dists/gradle-8.13-bin/<hash>/` 并预解压 + `.ok` 标记。
4. **签名**：releaseSigning 缺 storePassword（CI secrets），用 `-DANDROID_GRADLE_PROPERTIES` 或环境变量 `ORG_GRADLE_PROJECT_signingConfig=dailySigning` 切到仓库自带的 daily keystore。
5. **磁盘**：Gradle 打包 460MB assets 时中间产物可达 7-8GB；磁盘 <2GB 时 Docker/容器会崩、APK 被截断（zip 无 EOCD，Python zipfile 报 BadZipFile）。务必预留 10GB+ 空间，打包前删 `vcmi-app/build/intermediates`。
6. **产物验证**：APK 必须是有效 zip（Python `zipfile.ZipFile` 能打开、有 EOCD），仅看 `file` 输出会误判（截断文件头仍是 PK）。

## 共存安装（2026-11-29 追加）
- 目标设备 192.168.31.30:45415（小米 24031PN0DC / Android 16）已装官方 VCMI 1.7.3（签名不同无法覆盖，且含用户存档）。
- 解决：Gradle 打包时传 `ORG_GRADLE_PROJECT_applicationIdSuffix=.rtp`，新包名 `is.xyz.vcmi.rtp`，与官方版共存，存档互不影响。
- 新产物：`out/android-dist/VCMI-ReadyToPlay-Android-arm64-rtp.apk`（669MB）；已 adb install 到设备，真机截图确认首启直进单人地图列表（Arrogance 等地图齐全、无弹窗）。
