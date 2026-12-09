# Y300

<div align="center">
  <strong>面向 Yamibo / 百合会内容浏览与阅读场景的第三方 Flutter 客户端</strong>
</div>

<p align="center">
  <img alt="License: GPL v3" src="https://img.shields.io/badge/License-GPLv3-blue.svg">
  <img alt="Development status" src="https://img.shields.io/badge/status-active%20development-orange">
</p>

Y300 将论坛浏览、收藏同步、漫画管理和小说阅读整合在一个 Android 客户端中

## 功能

- **论坛**：浏览首页、版块和帖子，支持登录、搜索、标签、收藏、评分、投票、回复、发帖和编辑帖子；可在原生解析模式与网页模式间切换
- **社区**：个人资料、每日签到、好友、日志阅读与发布、私信和提醒
- **书架**：同步论坛收藏并整理为漫画或小说书架，支持分类、筛选、批量操作和更新检查
- **漫画**：纵向、LTR、RTL 阅读，记录进度，按章节下载为 CBZ
- **小说**：滚动与分页阅读、主题排版、导入本地字体、简繁转换、书签和章内搜索
- **本地数据**：书架、浏览记录、阅读状态、偏好和下载内容保存在设备上，支持本地备份与恢复
- **其他**：可自定义底部导航与界面风格、深色模式、简体/繁体界面、识别剪贴板中的论坛链接、缓存管理和应用内更新

## 下载

Android 版本通过 [GitHub Releases](https://github.com/QAQadws/y300/releases) 和 [Gitee Releases](https://gitee.com/QAQadws/y300-releases/releases) 发布，请下载名称类似下面格式的 APK：

```text
y300-v<version>-android-arm64-v8a-release.apk
```

目前仅提供适用于 `arm64-v8a` Android 设备的安装包。项目主体基于 Flutter，具备迁移至 iOS 的基础，但通知、应用更新等平台相关能力仍需适配。请只安装项目维护者发布或自行构建的 APK

## 本地开发

环境要求：Flutter 3.47.7（自带 Dart 3.13.5，与 CI 一致）、JDK 17 和 Android SDK。Dart 使用该 Flutter SDK 自带版本；具体 SDK 兼容范围以 [`pubspec.yaml`](./pubspec.yaml) 为准

```bash
git clone https://github.com/QAQadws/y300.git
cd y300
flutter pub get
flutter run
```

检查与构建：

```bash
dart format <本次修改的Dart文件>
flutter analyze
flutter test
flutter build apk --release --target-platform android-arm64
```

本地包在各自目录中检查。纯 Dart 包先执行 `dart pub get`，再运行 `dart analyze --fatal-infos` 和 `dart test`；`packages/forum_content_renderer` 及其 `example` 是 Flutter 包，使用 `flutter pub get`、`flutter analyze` 和 `flutter test`

修改 `lib/l10n/*.arb` 后运行 `flutter gen-l10n`，并检查 `l10n_untranslated.json`

公开分发前请配置自己的 release keystore，不要提交签名文件、密码、账号凭据或包含认证信息的日志

## 项目结构

| 路径 | 说明 |
|---|---|
| `lib/app` | 应用级装配：路由、主题、启动与存储统计 |
| `lib/core` | 网络、SQLite、偏好等基础设施 |
| `lib/features` | 按业务拆分的功能模块 |
| `lib/shared` | 跨模块复用的 UI |
| `lib/l10n` | 简体/繁体中文 ARB 文案 |
| `packages/yamibo_forum_client` | 论坛协议客户端（纯 Dart） |
| `packages/forum_content_renderer` | HTML 正文准备与渲染（Flutter） |
| `packages/forum_markup_core`、`content_title_core`、`continuous_image_geometry`、`html_pagination_core` | 编辑器语法、标题解析、图片布局与 HTML 分页等纯算法（纯 Dart） |
| `test/architecture` | 模块与包边界守护测试 |
| `doc/architecture` | 模块架构地图与阅读渲染、测试约束 |

贡献者请先阅读 [AGENTS.md](./AGENTS.md)；模块职责与跨模块流转见 [lib 架构地图](./doc/architecture/lib架构地图.md)，阅读器与渲染约束见 [阅读渲染与测试约束](./doc/architecture/阅读渲染与测试约束.md)

## CI

面向 `main` 的 PR、`main` push 和手动运行会触发 [`ci.yml`](./.github/workflows/ci.yml)。单个 Job 使用 Flutter 3.47.7 和 Ubuntu 24.04，对 App 和 `packages/` 下的全部本地包执行静态分析与测试，并对带示例的本地包运行示例或示例测试；依赖来源沿用锁文件中的镜像配置。测试样本随仓库提交，不依赖本地 `docs/html` 或签名资料

## 设计参考

Y300 的部分 UI 设计与交互参考自 [kodjodevf/mangayomi](https://github.com/kodjodevf/mangayomi)

小说阅读器的段落接续、渐隐和覆盖翻页动效参考了 [Wenku8_Flutter](https://github.com/mikufoxxx/Wenku8_Flutter) 的阅读器实现。Y300 根据自身的 HTML 分页和阅读器结构实现并调整了这些效果

参考代码及其原始版权和许可声明见 Wenku8_Flutter 的 [NOTICE](https://github.com/mikufoxxx/Wenku8_Flutter/blob/master/NOTICE) 和 [LICENSE](https://github.com/mikufoxxx/Wenku8_Flutter/blob/master/LICENSE)。Wenku8_Flutter 的 Flutter 组合版本按 GNU GPL v3 分发；Y300 源代码按 GPL-3.0-only 授权

## 免责声明

Y300 不是 Yamibo / 百合会官方客户端。论坛帖子、漫画、小说、图片及其他内容归原作者或相应权利人所有。使用时请尊重原作者，并遵守 Yamibo 的相关规则

## 许可证

Copyright (c) 2026 QAQadws and contributors

本项目源代码依据 [GNU General Public License v3.0](./LICENSE) 授权，许可证标识为 `GPL-3.0-only`。第三方名称、商标、内容和用户数据不属于本项目源代码许可证的授权范围
