# Y300 `lib` 架构地图

本文档说明 Y300 应用代码的模块职责与跨模块流转，属于说明性工程上下文；强制约束以根目录 [AGENTS.md](../../AGENTS.md) 为准。小说分页与恢复、HTML/图片渲染及测试样本归属见 [阅读渲染与测试约束](阅读渲染与测试约束.md)。

修改 `lib/` 前，先阅读「功能模块职责」中的目标模块；涉及跨 feature、论坛协议、持久化、缓存、阅读器或编辑器时，再阅读「跨模块流转」中的对应小节。

## 目录与分层

### 顶层目录

| 路径 | 职责 |
|---|---|
| `lib/main.dart` | Flutter 入口、全局初始化和启动前兼容维护 |
| `lib/app` | 应用级装配：路由、主题、语言、设置、启动、存储统计与剪贴板推荐 |
| `lib/core` | 无业务归属的基础设施：配置、网络、持久化、偏好、媒体、剪贴板与工具 |
| `lib/features` | 按业务能力拆分的 feature |
| `lib/shared` | 不属于单一 feature 的轻量 UI 与展示服务 |
| `lib/l10n` | ARB 文案（模板 `app_zh.arb`，另有 `app_zh_TW.arb`）及 `flutter gen-l10n` 生成的 `AppLocalizations` |
| `packages/` | 同仓本地包，见「本地包」 |

Riverpod provider 是主要的依赖组合和生命周期管理方式。

### `lib/app`

- `navigation`：跨 feature 路由。包括论坛链接 opener/routes、选区链接策略、`HistoryEntryRouter`、好友与消息路由，以及主壳导航项的顺序、隐藏项和持久化。
- `settings`：外观设置与界面风格。
- `theme`：主题 token、语义色和组件主题。
- `localization`：语言解析。
- `content_rendering`：把帖子卡片配色映射为原生 HTML 渲染主题，是 Native 配色的唯一来源。
- `storage`：组合各业务的存储统计 adapter、统一报表与缓存维护 provider；本地备份 provider 与跨模块刷新协调器位于 `local_backup_providers.dart`。
- `startup`：应用 bootstrap、主壳启动协调与书架就绪 gate、跨 feature 维护、账号/任务通知 Host，以及消息提醒的网络观测、前台探测和可见性 Host。
- `clipboard`：论坛剪贴板推荐，流程见「剪贴板推荐」。
- `Y300App` 还装配更新提示和后台 WAF 恢复宿主。

### `lib/core`

- `config`：应用配置、稳定存储 key 和技术性存储 key。
- `network`：共享网络基础设施与 forum client Host 边界。
  - `ApiResult`、`YamiboHttpGateway`（唯一 Host 传输：Cookie、会话与 formhash 存储、WAF 挑战检测/恢复协调、敏感 URI 日志脱敏）、WebView Cookie 同步、图片请求头和 URL 解析。
  - `yamibo_forum_client_provider.dart`、`yamibo_forum_transport_providers.dart`、`yamibo_forum_client_host_adapters.dart` 把 Host 传输、Cookie、会话、document/snapshot 缓存和表情目录存储注入 `YamiboForumClient`。
  - `Y300ForumHomeCacheOwnerStore` 保存远端确认的 UID 与登录 Cookie 摘要，允许未验证的冷启动只读同凭据账号的首页缓存。它不恢复认证身份，也不放宽其他缓存或写入权限；scope 与 Cookie revision 共同拒绝迟到结果。
- `persistence`：共享 SQLite 入口 `AppDatabase`，统一管理连接配置与 schema 生命周期。
  - 物理数据库为 `comic_shelf.db`，当前 schema v44。`app_database_migrations.dart` 是唯一升级链，注释记录各发布版本对应的 schema 版本；各级升级条件相互独立，支持跨多个版本升级。
  - 表名 catalog、创建/重建装配和升级链分文件维护，SQL 按 comic、novel、favorites、library、cache 五类 schema 组织。只有统一入口执行升级，消费者不得导入内部 schema/迁移文件。
  - 漫画、小说、收藏、共享书架和缓存消费同一入口；业务查询和事务归各 repository，跨模块批量 read model 保留 SQL join。
- `preferences`：类型化偏好 key、SharedPreferences 访问、provider 和旧偏好迁移。
- `media`：封面裁剪/焦点、图片降采样、显示 provider 和 Flutter 图片内存缓存调优。
- `clipboard`：可替换的 `ClipboardTextReader`/`ClipboardTextWriter` 及 Flutter 平台 adapter。读取时机由 app 协调，core 不自动读取。共享 writer 写入成功后，在当前 provider container 内记录最近 20 个完整原文的 SHA-256 自复制指纹；不读回验证、不持久化、不记录原文。帖子选区、标题栏/楼层/正文复制、日志复制和 opener 的失败复制补救共用该 writer；未接管的快捷键与平台内部动作不推断为自复制。
- `data_source`：把 `ApiResult`/`ApiError` 转换为 forum client 的 `DataReadResult`/`DataReadFailure`。
- `utils`：跨模块使用的小型解析工具和通用工具。

### `lib/shared`

- `widgets`：不属于单一 feature 的轻量可复用 UI。
  - 论坛原生 surface、头像、徽章/指标、下拉刷新、弹出菜单与操作面板、内联搜索栏。
  - 分页与滚动：`NativePaginationBar`（加载时三个控件原位禁用并居中显示进度）、`NativePageDropdownButton`（长列表提供跳页对话框）、`FeedPaginationScrollController`、回到顶部。
  - 加载与反馈：延迟加载状态、`NetworkContentReveal`（慢速首次加载后淡入）、图片首帧过渡、瞬时反馈与链接复制反馈。
  - `ForumInlineSelectionScope` 局部就地文本选择作用域；`shelf/` 书架封面、网格几何与配色。
  - `navigation/`：玻璃底栏及 `NavigationDockInsets`。底栏接收导航项和选中回调，入口配置及未读提示由主壳组装。主壳把 `Scaffold` 测得的覆盖高度交给页面：默认 `ListView` 通过 `MediaQuery` 避让，显式设置内边距的列表、网格及自定义 sliver 在滚动末尾消费该高度；独立页面、键盘可见时及书架多选时沿用各自的自然布局。界面风格用独立偏好键 `app.appearance.ui_style.v1` 保存，启动时与外观偏好并行读取，未设置或值未知时默认经典。经典模式使用贴底 `NavigationBar` 并让正文避开底栏；Premium 与 Standard 共用胶囊布局与交互，只切换玻璃渲染质量。
- `services`：`LocalizedErrorSummary` 把结构化失败转为本地化摘要，并去除 URL、Cookie 与 formhash 等敏感片段。

### 本地包

| 包 | 类型 | 公开入口 | 职责 |
|---|---|---|---|
| `yamibo_forum_client` | 纯 Dart | `yamibo_forum_client.dart`、`yamibo_forum_client_contracts.dart`、`yamibo_forum_client_adapters.dart` | 论坛协议客户端 |
| `forum_markup_core` | 纯 Dart | `forum_markup_core.dart` | attach/collapse 语法 |
| `content_title_core` | 纯 Dart | `content_title_core.dart` | 漫画/小说标题策略 |
| `continuous_image_geometry` | 纯 Dart | `continuous_image_geometry.dart` | 图片连续布局几何 |
| `html_pagination_core` | 纯 Dart | `html_pagination_core.dart` | HTML 文字坐标与分页切片 |
| `forum_content_renderer` | Flutter | `forum_content_renderer.dart` | HTML 准备与渲染 |

- `yamibo_forum_client`：不依赖 Flutter 与应用状态。包含 source-neutral 的读取/命令/资源/会话认证契约、Discuz adapter、来源装配计划（source plan）、document/snapshot 缓存端口和 WAF 边界。全部 Yamibo 请求构造、协议解析、成功证据与失败分类都在这里，feature 只消费契约结果。
- `forum_markup_core`：运行时无第三方依赖。统一 grammar/token、无损 AST、默认 16 层 parser 与 serializer，保留 UTF-16 偏移、原始标签/CRLF 和非法原文回退。包内纯测试与 App 的 Quill/预览/帖子编辑集成回归分别执行；不承载远端协议、附件状态或 UI。
- `content_title_core`：内部按 comic/novel 分工，运行时依赖 petitparser 和 characters，入口显式导出 12 个类型。漫画规则保持原文、18 runes 搜索裁剪与候选规则；小说规则保持作品清洗、纯文本章节标题与 36 grapheme 默认截断。App 保有 subject、provider、刷新、HTML、分页与持久化。
- `continuous_image_geometry`：运行时无第三方依赖，入口公开 16 个几何契约，生产 resolver/index、extent registry、anchor 与纯值归包。App 图片模型实现只读的 `ContinuousImageLayoutItem`；URL/缓存、业务 FlowPolicy、sequence position、诊断、未接入的长图/prefetch planner、真实 preload 与 Flutter/session/位置系统归 App。
- `html_pagination_core`：运行时只依赖 characters/html。负责 HTML 文字坐标、DOM 索引/切片、合法/受保护边界、有界 fit 搜索与协作切片；入口显式导出小型 parse/measure/cancellation 端口与纯值，DOM 树属于 `src` 内部。核心区分 UTF-16、源码点与字素，并保持原注释序列化。App adapter 保留论坛保护判定、语义锚点投影、chapter/key/cache identity、实际取消与 Flutter 测量；composer/hybrid/flowable 编排及阅读会话缓存归 App。
- `forum_content_renderer`：拥有 prepared document、单次 preparation、DOM 规范化、theme/style、callbacks、renderer、折叠、body/viewport，以及 `DiscuzFontSizePolicy`、颜色对比度/色调策略和 `ForumCollapseChrome` 的唯一实现。只经路径依赖复用 `yamibo_forum_client` 公开的图片来源纯策略，不依赖 App/provider、不装配传输或会话、不发起网络请求。包内 `README.md` 记录长正文、按需布局与绘制装饰端口的约束。

App 与测试只经上表公开入口消费各包，不导入包的 `src/`。纯 Dart 包在包目录运行 `dart analyze --fatal-infos`/`dart test`，`forum_content_renderer` 及其 example 使用 `flutter analyze`/`flutter test`；包与 App 的边界由 `test/architecture/` 守护，CI 覆盖全部包。包与 App 的测试样本归属见 [阅读渲染与测试约束](阅读渲染与测试约束.md#测试样本归属)。

### Feature 分层

大多数 feature 采用轻量 Clean Architecture 分层：

- `data`：本地持久化、codec、平台集成服务、Riverpod provider 装配，以及对 forum client 契约的消费。远端协议解析与请求构造统一在 `packages/yamibo_forum_client`，不在 feature 数据层。
- `domain`：稳定模型、repository/服务契约、业务策略、分类器和解析器，原则上不依赖 Flutter Widget。
- `application`：组合领域契约的用例/生命周期协调对象，以及 feature 的 provider/Host 装配入口；状态与显示映射留在 presentation。
- `presentation`：页面、controller、adapter、视图状态、Widget，以及必须依赖 Flutter 布局/渲染的阅读与 HTML 展示服务。

依赖方向优先保持 `presentation -> domain <- data`，由 provider 在边界处装配实现。跨 feature 调用优先经过公开 contract、service、adapter、bus 或 use case，不直接穿透另一个模块的私有数据库或页面状态。

共享能力的归属：漫画/小说/收藏共用书架能力在 `library_shared`，图片阅读器在 `reader_shared`，发帖/回复/帖子编辑共用编辑器在 `composer_shared`，通用 HTML 正文在 `content_rendering_shared`。

## 功能模块职责

### `app_update`

Gitee Release 更新检查、版本/校验和解析、APK 下载与校验、后台下载事件、安装权限、安装/外部打开和更新弹窗协调。

### `auth`

- API 与 WebView 登录、登录进度和认证状态 controller。
- 公共 `VerifiedSessionOwner` 模型归 domain；认证 controller 与 `verifiedSessionOwnerProvider` 归 application。账号绑定的资料、签到、WebView 和路由共享唯一的 `(uid, revision)` 来源，同 UID 退出重登也使旧 owner 失效。
- 会话恢复/校验、密码登录与登出经 forum client 的 `session`/`passwordLogin`/`logout` 契约；formhash 由包内 provider 统一提供，本模块不自持。

### `backup`

- 纯本地备份导出与恢复：`.y300backup` ZIP 归档，含 `manifest.json`、SHA-256 校验与版本兼容检查。
- `LocalBackupPolicy` 维护显式白名单：只打包书架、章节与阅读进度、小说正文与书签、收藏目录、浏览记录，以及外观/导航/阅读偏好。严格排除可再生缓存表（`cached_*`）、草稿库、设备路径字段与登录 Cookie/凭据；恢复时清空下载/搜索刷新/收藏解析等运行队列和暂存表，防止旧任务引用被替换的作品。
- 恢复在现有 SQLite 连接的事务边界内原子替换并执行 `PRAGMA foreign_key_check`，失败时回滚到内存快照，不关闭活跃连接。
- 应用级 provider 与跨模块刷新协调器归 `app/storage/local_backup_providers.dart`；入口在「更多 → 数据与存储」。

### `cache`

- 统一可再生磁盘缓存：图片、原始 HTML、解析快照、受保护封面、retention 分类、统一容量预算/LRU 裁剪、写入通知、缓存自身容量统计/手动导出和论坛图片预加载。
- 图片预加载按优先级排队：阅读器显式重试与 seek 经有界快速通道插到慢速后台预取之前。
- 首页快照保持最后可用值，并以相同 scoped key/codec 维护单条有界 SharedPreferences 镜像，首屏不等待书架 SQLite。普通清理保留镜像；显式首页 owner 失效同时清除两份并隔离迟到读写。
- 文档缓存、解析快照与首页镜像的 provider 归 `document_cache_providers.dart`，论坛客户端、缓存失效和容量预算都从该入口取得服务；`image_cache_providers.dart` 重新导出同一组 provider。
- 受保护图片字节经包内 `ForumResourceClient` 流式获取，本模块只做落盘、索引与预算。
- 全应用统计装配与依赖报表的维护 provider 归 app/storage，业务统计归各所有者；cache 不反向导入 app。

### `comic`

- 漫画数据、书架、详情和阅读器。负责章节发现与 TID 顺序、刷新/搜索 fallback 工作流、重复合并、封面与阅读进度、评论页、持久化下载队列、单章 CBZ 产物和下载图片限速。
- 仓储/队列契约与目录 URL 写入端口归 `domain/repositories`；下载、reader/parser 契约与纯 detector/HTML parser/aggregation 归 `domain/services`；具体 SQLite/文件实现及 network reader/refresh adapter 归 data。domain 不导入 provider 或 data。
- data provider 按 parsing、episode refresh、reader service 三组装配；刷新 workflow provider 装配 queue/applier/收藏首刷。
- 章节目录、帖子发现与标签目录经 forum client 读取契约消费业务投影；标题纯核心经 `content_title_core` 公开入口消费，subject 元数据映射与 provider 归应用。
- 阅读器手动重试成功的探测有 10 秒冷却；应用进入后台时使冷却失效并 flush 阅读进度。

### `composer_shared`

- 发帖、回复与帖子编辑共用的编辑器基础设施：source/Quill surface、BBCode 转换与预览、`collapse=0` 原子 embed/编辑流程、附件语义与预览解析、编辑偏好、通用 controller 基类和错误呈现。attach/collapse 语法与无损模型经 `forum_markup_core` 公开入口消费。
- 表情目录、图片上传权限/上传、未使用附件目录与删除经 forum client 契约执行。
- 草稿 repository 与可选失效能力归 domain，data 保留存储和装配。application 层：
  - `ComposerDraftCoordinator`：防抖、串行落盘、flush/discard 和退出快照。
  - `ComposerUploadSession`：订阅/取消/代次及单次批次收尾。
  - `ComposerUploadBatch`：选择顺序与成功 aid 去重。
- controller 保留状态映射、插入/revision 和提交。删除屏障与会话代次隔离旧写入和异步结果；reset、退出、重建也拒绝迟到的 picker 和上传事件，新编辑可重新创建草稿。
- 草稿能力由调用方决定：帖子编辑明确关闭持久化草稿，日志保持独立的 HTML 草稿规则。

### `content_rendering_shared`

- App 的 HTML 公共装配入口，外部通过 `content_rendering.dart` 使用，重导出本地 Flutter 包 `forum_content_renderer`。
- App 保留完整的阅读偏好及其 repository/policy/controller/设置面板、正文字体绑定（经 `fonts` 公开入口解析）、本地化 labels 投影、默认 URL/Cache Host，以及兼容的 renderer/style/text resolver。四项排版值经 renderOptions 投影；const 默认 preparer 直接调用包内 preparation pipeline。小说正文转换和章节缓存身份继续使用完整偏好。
- prepared 资源是不可变纯值，准备与显示/阅读器缓存分类保持独立。Cache adapter 保存 spec/request、owner/retention、尺寸、scoped 预取及 referer。
- 可监听绑定更新 Host/viewport 和图片点击启用状态，事件读取当前 callbacks。嵌套折叠更新 labels 时保留正文 Element、已测高度及展开状态；完整 options/theme/block spacing/layout/baseUri 变化使样式缓存失效，迟到图片回调检查绑定与显示代次。
- 编辑器经包公开入口共用 Discuz 字号和 `ForumCollapseChrome`；Native 配色由 `app/content_rendering` 映射唯一的 `ThreadDetailNativePalette`，帖子业务桥接归 thread。

### `favorites`

- 论坛收藏同步、单帖解析与收藏书架。负责同步限流、本地持久化及收藏书架，不直接持有漫画/小说导入实现。
- 执行上下文、mode/kind 和 governor 契约归 `domain/services`；默认串行与完成后 700ms 冷却的实现归 `data/services`，跨 feature 只消费领域端口。
- 收藏目录读取与收藏/取消收藏命令经 forum client 契约，提交后的目录回读确认在包内。
- 同步 facade 保留 single-flight、整组分页校验和完成流程；`FavoriteDetailFiller`、`FavoriteSyncMaintenance`、`FavoriteSnapshotWriter` 分管详情补全、历史维护/全量合并与 v1 快照。详情经现有 ingest registry/runner，最终合并的 workId 写回本地；finishSync 后等待快照再发最终通知，失败时保留已写入的详情。
- 单帖解析：已确认的收藏和书架选择动作按账号/TID 写入持久化解析任务（`favorite_parse_jobs`），不触发目录扫描或首次全量同步；收藏按钮等待远端确认与任务持久接收。启动时恢复当前 owner 的任务，合并在途请求并支持显式重试，后台复用 ingest 流水线与请求 governor。单帖结果不替换目录基线；取消收藏等待已调度的工作结束后，再按最终绑定清理。
- SQLite facade 与可选 shelf snapshot 接口保持稳定。内部 sync/category store 与 shelf read model 共用原连接 Future，行解码集中，SQL/事务、批量 JOIN 和分类/封面规则不变；外部不得绕过 facade 访问内部 store。

### `fonts`

- 共享本地字体库，公开入口 `fonts.dart`。负责字体导入（file picker）、校验（`.ttf`/`.otf`，单文件上限 64 MiB）、运行时加载、选择器 UI 与存储统计 adapter。
- 字体文件保存在应用支持目录的 `fonts/` 下，由单一实例管理变更，`index.json` 经临时文件与备份原子写入；运行时加载失败的字体不写入字体库。
- 各场景的字体选择（小说阅读器、HTML 阅读偏好）由各自的偏好持有，本模块只提供库操作与解析。

### `forum`

- 论坛壳、解析模式首页/版块列表和 WebView 模式。负责模式偏好、SWR 与轮播聚合、WebView driver/runtime、Cookie bootstrap、网络/视觉策略、链接路由、论坛收藏入口，以及应用前台内不可见的普通 WebView WAF 挑战宿主。
- 首页/版块列表读取经 forum client 的 HTML-first 契约，document/snapshot fallback 在包内。
- 首页缓存只恢复精确 URL 的轻量轮播比例提示，后台刷新和实际解码后恢复尺寸。同来源、同缓存账号的认证确认保持已显示的首页，其他身份变化仍隔离。
- 版块列表传输失败时保留已显示内容和滚动位置并给出瞬时提示；认证或业务拒绝仍 fail closed。

### `history`

- 浏览记录数据库、记录/查询/分组/清理/保留策略、Debug 日志和记录页。
- 记录类型覆盖帖子、漫画、小说与日志；日志以作者 ID 和日志 ID 的复合身份保存，继续使用现有 v1 数据库。

### `image_loading`

通用应用图片 source/provider/cache manager、预取接口和 `AppImage` 展示封装。不要与业务化的 `cache` 所有权/retention 规则混为一层。

### `library_shared`

- 漫画、小说、收藏共用的书架/详情/选择模式抽象：模块 adapter、统一 controller/page、排序筛选、视图偏好、书架状态、刷新总线、任务进度/通知、批量阅读状态、封面预热和作品清理契约。
- `LibraryStateRepository` 与可选书签查询端口归 `domain/repositories`，持久化实现与 provider 归 data。
- 共享阅读菜单可由 `ReaderOverlayScaffold` 展示，也可由页面的 Scaffold 承载底栏。小说页使用后者，让浮动提示随可见菜单移动，菜单开合时保持正文视口和分页尺寸稳定。

### `messages`

- 原生消息目录、单人及已有群组对话、用户名发送、提醒列表与按类型/作者屏蔽。读取和命令经 forum client 契约；负责账号隔离、取消、分页合并、延迟失效刷新、输入生命周期和正文展示。
- 消息提醒：forum client 从普通响应中被动提取提醒观测，`app/startup` 的 Host 绑定已验证会话与来源 scope 后驱动导航角标。事件驱动的校准默认开启，周期性前台探测需显式启用；不持久化载荷、凭据或请求状态。
- 跨 feature 链接由 `app/navigation/message_routes.dart` 装配；不自建协议，不持久化私信缓存。

### `more`

更多页、关于页、外观与界面风格入口、数据与存储页、统一缓存上限设置、清理/统计/手动导出，以及 Debug 原型工具（本地论坛 HTML 样本只打包进 Android debug 构建）。

### `novel`

- 小说数据、书架、详情和阅读器。负责来源元数据与章节同步/恢复、帖子章节网关、正文解析、HTML-first 纵向渲染、混合分页、分页缓存/取消/性能策略、每章公共位置、作品最近引用、章节完成、书签/搜索和显示偏好。分页与恢复的详细约束见 [阅读渲染与测试约束](阅读渲染与测试约束.md#小说分页与阅读恢复)。
- 作品标题清洗与纯文本章节标题策略经 `content_title_core` 公开入口消费；HTML 准备/分页、provider 与同步持久化归本模块。
- 作者帖正文经 forum client `threadAuthorPosts` 契约以 `version=1` 读取。生产更新统一使用当前来源 metadata、chapter sync 与 update service；`LocalNovelRepository` 只保留活跃的本地持久化，不承载 fixture 或旧刷新链。
- 显示偏好：
  - 纯 Dart 的 `NovelReaderDisplayPreferencesCoordinator` 集中预览节流、防抖、串行保存及当前失败回滚；页面装配显示/本地化回调，provider loading 停用旧任务，新协调对象承接旧写入屏障。controller 保有偏好状态映射与持久化。
  - 繁简预览复用当前原始正文构建语义文档，按会话/正文/转换模式复用在途工作，正文 renderPreferences 随文档实际转换来源一起切换。保存复用该结果，不重读章节、不再次重建正文或分页，并校验提交/会话/章节与在途写入，保证重建后的最新选择最终落盘。
- 纵向阅读：`NovelReaderVerticalSessionCoordinator` 管理 ready、恢复、帧/主题与切章等待的请求身份；失败时同一正文用新 token 恢复已确认的 ready 和可见 offset。页面保有 Flutter 滚动控制器、帧调度与正文几何采样。
- 阅读状态：
  - `NovelReadingSessionCoordinator` 管理真实阅读资格、可见性和稳定的章末确认；scoped committer 与 `NovelReadingStateRepository` 在共享数据库事务边界内核对会话及 mutation revision。每章位置、最近引用与必要的完成更新原子提交。
  - 单章重置保留书签并回退最近引用；整作品重置经可选的 `NovelWorkReadingResetRepository` 清空所有公共位置、最近引用和当前完成证据，保留书签及旧/未来完成版本。
  - 作品级 mutation epoch 拒绝包括未首存章节在内的旧 producer，章节变更仍独立隔离；旧完成标记隔离，新报告带独立的 percentBasis。
  - controller 从加载开始隔离旧会话，迟到的进度 flush、章节加载和错误页更新不投影到新状态。暂停时先拒绝新报告再保存已确认快照，旧 owner 不得晚写覆盖。
- 来源阅读：小说来源入口显式绑定不可变的目录上下文，`NovelSourceReadingAdapter` 经 thread 中立正文端口复用相同的仓储/committer/mutation barrier；只跟踪已知 tid/pid 的实际可见正文，恢复与布局补偿只读，互动入口独立。
- 阅读器返回时接纳最新公共位置：同章变化复用正文恢复，其他章变化只刷新目录与最近引用。

### `posting`

新主题发布流程。发帖准备与提交经 forum client preparation/command 契约；负责版块/类型/标签/特殊主题与投票建模、提交结果映射，并在 `composer_shared` 之上提供发帖 controller/page。

### `profile`

- 当前用户与指定用户资料、账号摘要、每日签到、好友列表、日志列表/详情及原生 HTML 日志编辑器。资料、账号摘要、公开资料/日志、好友目录/删除、好友申请/接受/解除和签到均经 forum client 契约，并按 viewer、会话代次、取消与请求 generation 隔离。
- 好友页包含我的好友、在线会员、最近访客和我的足迹，按已验证账号与会话 revision 隔离路由状态，不持久化目录。翻页失败重试会重新加载失败的目标页。好友卡片按协议返回的资料链接复用既有 URL 路由；资料链接/私信路由由 `app/navigation/friend_routes.dart` 装配。
- 提供原生主题/回复、日志、好友目录、消息中心与单人对话入口，完整消息工作流归 `messages`。
- 原生日志详情在成功内容可见后，经 history 的 recorder 保存浏览记录。
- 新建日志由独立的领域快照/repository 和保存协调组件接入账号草稿，SQLite `blog_drafts.db` v1 每账号一份、不自动过期；编辑已有日志和评论不保存草稿。
- 本人资料设置按已验证的服务器目的地址进入绑定账号的受管 WebView。
- 好友操作只在 `applied` 后更新页面，未知结果不重发，临时表单与输入不持久化。

### `reader_shared`

- 漫画与帖子图片阅读共用的引擎：连续/横向分页阅读、真实可见位置、预加载窗口、图片 preparation、长图切片、缩放/手势、阅读偏好、简繁转换、性能诊断和图片导出。
- 图片几何经 `continuous_image_geometry` 公开入口消费，`ContinuousImageItem` 实现只读输入接口。Host 管理布局索引失效、尺寸与 frame/会话拦截；sequence position 和实际 preload 归应用。
- 协调对象（不经公开 engine barrel 导出）：
  - `ReaderImageSessionCoordinator`（纯 Dart）：集中 opening 的 owner/revision/generation。普通 rebuild 保留 token，同 owner 刷新及退出使旧 token 失效；尺寸、extent、decode、frame 与 retry 回调保留会话/位置/controller identity 校验。
  - `ReaderRestoreCoordinator`：恢复 single-flight 与失效。
  - `ReaderSeekCoordinator`：预览、120ms 节流、锁与请求身份。旧完成不解新锁，也不污染新位置或诊断。
- 引擎拥有 Flutter 控制器、帧调度和 `ReaderPositionState`；vertical driver 失败只释放自己的请求，图片 store/preload 保留独立的取消和代次。
- 图片失败与重试：
  - `ReaderImageSessionStore` 是图片显示失败与重试状态的唯一来源，`ReaderSessionImage` 只按其渲染。重试在途时隐藏重试按钮并延迟显示加载指示，避免重复网络请求；本地 decode 失败经递增的 retry token 恢复。外部 retry token（如漫画自动恢复）同步并入 store，行回收后重新挂载仍能清除失败状态并解除失败退避。
  - 手动重试成功后，级联恢复活动窗口内其他失败图片。重试期间忽略非重试预加载的失败，强制重试会取消同一图片较早的非重试任务。
  - 失败或取消的预加载不记为完成。应用进入后台时暂停非重试预加载；回到前台且阅读器路由重新位于栈顶时，自动恢复活动窗口内的失败图片，owner 或会话重置时清除待恢复状态。

### `reply`

帖子回复与楼层回复。回复准备与提交经 forum client preparation/command 契约，楼层回复的动态字段封装在包内 opaque token。主帖和楼层回复统一由 `ReplyComposerController` 提交，编辑期间的正文与草稿沿用 `composer_shared`。帖子详情打开编辑器，收到已确认发送的结果后刷新当前页。

### `search`

- 搜索读取经 forum client `forumSearch` 契约（formhash、POST、redirect 校验与结果页解析在包内）。负责搜索调度器、限流、查询 generation 隔离、自动分页搜索页和漫画 fallback 编排。
- `ForumSearchTimingPolicy` 归 `domain/services`，提供调度器与漫画持久化搜索队列共用的默认 10.5 秒节奏；限流与调度实现归 data。

### `startup`

- 可配置导航的懒加载主壳与跨书架选择操作。默认显示论坛、收藏、漫画、小说、记录和更多，日志与消息默认隐藏，可在导航设置中启用；重复点按当前底栏项会让该页滚动到顶部。
- 页面持有每个主壳独立的 app/startup coordinator/token 与可同步读取的书架就绪状态；启动 provider 和账号/任务通知 Host 归 app。收藏/漫画/小说的 tab 和独立路由共用主壳的就绪状态。
- 首屏：等待漫画封面合并恢复时先展示书架顶栏和固定高度的分类占位，随后启动书架读取和任务装配。论坛等前台页面立即挂载，ready 不重建已显示的页面。
- 维护任务：来源封面整理在后台分批执行，下载目录仍按单部作品维护封面。预算/队列/可再生缓存维护独立运行，下载在 storage gate 后恢复。启动不执行旧自定义封面的全量迁移；旧版本仍沿 SQLite 升级链升级，旧自定义封面的迁移问题不在兼容维护范围内。
- 主壳装配 `app/clipboard` Host，等待 readiness 和 UI 可用后才处理已有的剪贴板机会；临时 SnackBar 浮在底部导航上方、不作为导航布局的子组件，书架选择模式暂停提示。这不延迟普通页面挂载。
- 通知、草稿附件维护与 client profile/图片 transport 预热的失败相互隔离；dispose 停止迟到的后续启动，共享 queue/scheduler/bridge 仍由 provider container 拥有。

### `storage`

- 下载根目录选择、目录/文件名规范化、原子 JSON 写入、漫画 CBZ 定位和下载存储模型；不负责具体业务下载队列。
- 提供下载统计、通用统计组合/表计数 helper 与共享数据库物理文件容量 adapter。业务表配置归各 owner；app 聚合保留原分类及 slice 顺序，共享 SQLite 主文件容量只计一次。

### `tags`

论坛标签索引与查询、标签主题页；标签主题列表读取经 forum client 桌面 HTML 契约，分页复用 `NativePaginationBar`，总页数按能力开放。为帖子内容分类和漫画/小说识别提供元数据。

### `thread`

- 帖子详情核心。详情、回复分页、只看楼主、评分/点评的准备与提交、投票、收藏动作、楼层定位经 forum client 契约；负责内容分类、HTML-first 正文准备/主题适配/缓存图片、原生帖子页、历史记录和帖子图片阅读器桥接。
- 翻页传输失败时保留已显示内容、草稿和滚动位置并给出瞬时提示；认证或业务拒绝仍 fail closed。
- 帖子编辑的表单准备、提交与图片附件删除契约在包内；本模块负责编辑 composer 工作流、提交回读验证、capability gate、原生编辑页及 WebView fallback。

## 跨模块流转

### 论坛请求、会话与 WAF

- 所有 Yamibo 业务请求经 `yamiboForumClientProvider` 提供的 `YamiboForumClient` 发起，协议构造、解析与成功/失败语义在 `packages/yamibo_forum_client` 内。Host 传输统一由 `core/network` 的 `YamiboHttpGateway` 承担，共享 Cookie、`YamiboSessionStore` 与 formhash。
- feature 不得绕过 client 自建第二套请求或会话路径。唯一例外是 App-bound 的 `ForumWebViewRedirectResolver`，只用于跟随 WebView 受管站内跳转并返回最终 URI。WebView 登录/浏览产生的 Cookie 通过同步服务回写。
- WAF 挑战判定：同站 HTTP 405，或 `x-tengine-error` 去除首尾空白并忽略大小写后精确等于 `denied by http_auto_ratelimit`，由包内共享响应头规则判定。
- 恢复流程：共享 coordinator 只在应用处于 `resumed` 时挂载不可见的普通 WebView；Cookie 回灌后仍须通过原生探针确认，才允许原业务请求重放一次。页面加载完成或出现 Cookie 都不能单独视为成功。
  - 普通恢复以论坛首页为探针。
  - 每日签到状态查询由包提供当前账号的原生响应校验；Host 只允许固定的只读签到页进入后台 WebView，按地址和账号隔离恢复结果与冷却。原生探针沿用查询请求头、禁止跳转，且必须通过同一签到 parser；提交用的一次性 GET 不进入验证或重放。
- 其他 `denied by` 返回结构化安全失败，不自动启动浏览器，探针不得确认通行。受管拒绝的原始正文在 Dio 解码/图片流封装前关闭，不读取脚本，也不增加图片嗅探缓冲。

### 写命令结果

写命令结果统一区分 `applied` / `rejected` / `notSent` / `outcomeUnknown` / `unsupported`。只有 `applied` 才允许更新本地数据、刷新页面或同步书架；`outcomeUnknown` 不得自动重发。失败呈现使用本地化固定文案，不展示服务器原始消息、JSON、XML/CDATA 或 HTML。

### 论坛壳与链接路由

- 论坛壳根据持久化模式进入解析模式或 WebView。受管站内链接由 forum router 分流到原生帖子、发帖、回复、用户资料等页面；无法原生承接的流程保留 WebView 边界。
- 正文链接点击统一由 `app/navigation/forum_link_opener.dart` 组合既有 resolver、原生工厂、thread locator 与受管 WebView。站外内容链接只复制实际地址：经共享 `ClipboardTextWriter` 和 `shared/widgets/link_copy_feedback.dart`，写入成功后显示本地化提示，失败或来源失效不报成功。
- 消息、日志/资料、小说、首页轮播和内置网页的站外内容导航使用同一复制反馈，并保留各自的站内分流及来源 session、owner 与请求代次；楼层不嵌套同一 `session.run`。相同目标只有在旧 lease 仍有效时才能共享在途导航，旧结果不会清除后来的请求。
- 正文纯文本 HTTP(S) 网址检测与显示链接化由 `forum_content_renderer` 的中立能力提供，按 UTF-16 匹配，默认关闭。App `DefaultForumHtmlRenderPreparer` 只在原生帖子详情显式开启，该开关进入准备缓存身份，不持久化为阅读偏好；漫画共享卡片、小说及其他 HTML 消费者保持默认规则。

### 正文就地选择与复制

- 帖子详情（1 楼标题、单楼正文/长帖单分块、点评、评分）、漫画评论卡片与日志详情（标题、正文与单条评论）统一通过共享 `ForumInlineSelectionScope` 提供无额外外框/顶栏的纯原生局部就地文本选择。常态不挂载 `SelectionArea`，进入时用稳定 `GlobalKey` 原位挂接而不重建 HTML 正文或折叠块。
- 进入选区时夹紧触发坐标并智能选中短句/短段（超长段改为选中所在视觉行，兜底选中词）且立即弹出原生工具栏；折叠的点评/评分自动展开，纯无字区域自动退出；激活期间禁用下拉刷新与正文图片/链接点击并屏蔽外部误触跳转。复制成功、点按选区内外清空选区或系统返回均自动退出选择模式。
- 帖子楼层正文经 `ThreadInlineBodySelectionScope` 按需缓存 `ForumSelectedLinkSource` 接入选区打开链接 opener；日志等未接入消费者保留默认菜单（仍经共享 writer 复制并自动退出）。
- `ForumSelectedLinkPolicy` 先检查全部网址出现次数，再复用 resolver 的本地 `resolveBrowsable`，只接受唯一且完整的可信论坛浏览目标；未知视图过滤参数原样交给 WebView。`ForumSelectedLinkSource` 保留 HTML 原文硬换行和块边界，拒绝无法证明完整的 URL 前缀；选区 range 只用于身份，不投影到 DOM。
- 菜单点击时重新校验选区及来源，先关闭工具栏并退出选择模式，再用独立 selection session 导航；选区文本或范围变化立即退休旧回调。可控的 Copy 只经共享 writer 写一次，成功后自动退出（或按平台收尾），迟到结果不清除新选区。
- 手动选区打开不受自动检测可用性、提示历史或自复制指纹影响，也不预先探测网络。

### 剪贴板推荐

- 链路：`app/clipboard` 的 process runtime → coordinator → core 读取端口。剪贴板提示始终启用，不提供设置入口，旧的关闭偏好不再参与门控。
- 检查时机：首次冷启动及真实的 `hidden/paused → resumed` 各产生一次检查机会；临时 inactive、tab 切换与 rebuild 不触发。最多一个平台读取在途，外加一个合并等待意图。
- 去重：设备 SharedPreferences 只保存最近一次实际提示目标的 SHA-256 指纹，重启后相同目标保持静默；提示过另一个目标后，再复制前一个目标可以重新提示。该技术偏好不随备份迁移。另有共享 writer 在内存中保留最近 20 个成功自复制的原文指纹。
- 识别（policy 只做本地识别）：
  - 帖子、楼层、版块和明确的日志详情；合并等价的原生 thread/post/forum/blog 目标，多个不等价目标静默忽略。无法证明视图参数等价时保留原 URL，确认浏览身份后仍经受管 WebView。
  - 日志身份保留作者、日志和完整评论定位意图，只通过包公开的 `ForumReferenceResolver.resolveBlogDetailReference` 委托已有来源 parser 取得完整详情证据；未知字段/锚点不删字段证明，日志目录与作者页不自动推荐。
  - 公共 opener/原生工厂映射到 `ProfileBlogDetailPage`，保留评论页码、ID、末页与聚焦。
- 门控：主壳 readiness、认证就绪、前台焦点、无键盘、当前路由、选择模式和路由过渡共同门控；路由 observer 等待进入及退出过渡完成（`TransitionRoute.completed`）。`Y300App` 桥接更新评估/弹窗与 WAF active/retiring gate，它们同步退休旧的自动读取及候选，但保留用户已确认的打开，允许 locator 经共享 WAF 恢复继续导航。通知不在 build 阶段直接重建 UI。
- 展示：Host 经既有 ScaffoldMessenger 展示浮动 SnackBar，6 秒后自动消失，显式 `persist: false`，不显示关闭图标；真正展示才记入历史，到期或下滑关闭结束候选。同一 Host 最多一个队列条目，展示/关闭按独立提示身份收尾，不清空或抢占业务反馈。
- 打开：只有用户点击提示才调用公共 opener；打开自身的 route push 保留该次 lease，背景、失焦、owner、认证加载或宿主失效拒绝迟到结果，来源保护继续归 opener/locator。
- 读取失败静默结束本次机会；不联网探测，不记录原文或 URL，也不影响手动正文/选区打开。

### 帖子正文与 HTML 渲染

- 帖子详情通过 `ThreadContentClassifier` 使用 fid/typeid/tag 判断内容类型，tag 数据来自 `tags`。
- 正文通过 `content_rendering_shared/content_rendering.dart` 进入共享 HTML-first pipeline，统一处理 DOM、主题颜色、图片来源、折叠块和渲染缓存；漫画评论、小说、profile 和 messages 使用同一公开能力。thread 保留页面和阅读桥接，宿主负责配色、图片 owner/retention 与缓存装配，不另建 HTML 子集。
- 准备、渲染与图片 Host 的约束见 [阅读渲染与测试约束](阅读渲染与测试约束.md#html-准备与渲染)。

### 收藏同步与书架

- 收藏同步由 `favorites` 保存远端条目，再通过 ingest registry 调用 `comic`/`novel` 的导入服务；单帖解析任务复用同一流水线。
- 漫画收藏与手动入库共用 `ComicInitialEpisodeAssembler`：目录依据解析出的 catalog URL 判定；无目录且取得图片时，自身章节与历史链接按 TID 去重合并并排序，以有效源帖 URL 入库，章节原位更新，图片引用补入但不覆盖阅读状态和离线缓存。
- 成功导入、刷新、删除或阅读状态变化后，通过 `LibraryShelfRefreshBus` 和共享状态 repository 通知对应书架，不直接操作页面 controller。
- 统一书架和统一详情页依赖 `library_shared` 的 `ShelfModuleAdapter`、`DetailModuleAdapter`、选择动作和 purge 契约，不直接依赖漫画/小说/收藏的私有 repository。跨模块长任务通过 `LibraryTaskProgressHub` 与通知桥接发布进度。

### 漫画刷新与下载

- 漫画刷新先做当前帖/目录发现与增量合并，直接发现不足时再进入搜索 fallback 或持久化搜索刷新队列。
- 搜索 fallback 保留第一页全部章节结果参与去重合并，不计算标题相关度。正文只选去重并排除源帖后数值最高的三个 TID；已被源帖或此前正文发现链接覆盖的候选跳过，且不补取第四个。
- 下载入口只向 `ComicDownloadQueue` 入队，worker 串行调用下载服务并写入 CBZ。下载队列和搜索刷新队列均由 `startup` 恢复。

### 图片阅读

- 漫画与帖子图片阅读通过 capability/adapter 接入 `reader_shared` 的 `ImageReaderEngine`。连续布局几何由 `continuous_image_geometry` 计算，控制器与补偿执行留在引擎；图片缓存与预加载经 `cache` 服务完成。
- owner/session generation 是章节或帖子切换的异步边界，旧回调不得污染新内容。
- 漫画的上一章动作也可由章首的反向点按，或反向拖动超过阈值后松手触发；目标按漫画章节顺序和现有切章事务解析。横向模式从上一章的评论尾页起步，连续模式或没有尾页时落在最后一张图。评论位置只在阅读器会话中使用，图片恢复、进度和完成判定仍以真实图片为单位。

### 小说阅读

- 纵向正文复用 HTML-first 渲染准备；分页模式由 `novel` 的文档模型、分类器和混合分页器负责，复杂 HTML 测量属于 presentation 布局能力。
- 纯坐标、DOM 索引/切片及有界 fit 决策由 `html_pagination_core` 唯一实现，App 通过小型适配器传入完整候选测量并投影业务锚点；composer/hybrid、分类与测量资源归应用。
- 小说作者帖读取固定经 forum client `threadAuthorPosts` 契约使用 `version=1`，不得改成 `version=4`。
- 锚点、繁简转换、调度、复杂切分、测量一致性与缓存约束见 [阅读渲染与测试约束](阅读渲染与测试约束.md#小说分页与阅读恢复)。

### 编辑器、发帖、回复与帖子编辑

- `posting` 与 `reply` 只保留各自的表单建模与提交结果映射，preparation/command 协议在 forum client 内；编辑器、草稿、附件上传、表情与 BBCode 由 `composer_shared` 统一维护。
- `thread` 的帖子编辑复用该 surface。每次进入必须重新 GET 编辑表单，不保存或恢复编辑草稿。只有 capability allowlist 内的普通表单开放原生提交；未知、复杂或结果无法确认的状态必须 fail closed 到 WebView，或停留当前页保留内容。提交后由 app 回读编辑表单证明最终状态。
- `collapse=0` 的语法、递归解析与序列化归 `forum_markup_core`，应用只消费公开入口；Quill、独立折叠编辑页与附件/草稿/上传归 `composer_shared`，视觉 chrome 唯一实现归 `forum_content_renderer`。collapse 在 Quill 中是不可被外层格式包裹的原子块，内部仍可包含已支持的 BBCode、表情、附件和嵌套折叠。非法、行内、交叉或超深结构必须保留原始源码，不得猜测修复或丢失内容。

### 日志草稿

- 日志草稿由 `profile` 独立保存原始 HTML 和发布设置，复用公开的 SQLite 生命周期管理及选图契约，不进入 BBCode 草稿库。
- 账号切换使旧 UI 和异步任务失效。提交前保存待确认标记，`applied` 才删除；结果未知时必须经用户核对后解锁。
- 图片只存 ID/原地址，经 forum client `blogMedia` 的相册回读能力校验后重新生成凭据。
- `BlogDraftStorageAccountingAdapter` 使用 `BlogDraftRepository.usage`，由 app/storage 组合进草稿统计；不清理服务器图片或持久草稿。

### 浏览记录

页面访问由 `history` 的 mapper/recorder 统一落库，`app/navigation` 的 `HistoryEntryRouter` 再按记录类型打开帖子、漫画、小说或日志目标。日志重开始终进入原生详情正文开头，使用 `BlogHistoryTarget` 恢复作者与日志身份，不沿用评论定位；日志 route 内去重并校验 controller 与账号会话，后台读取和内置网页日志不记录。

### 缓存、存储与备份

- 图片、HTML 文档和解析快照写入后通过 `CacheMutationBus` 通知统一预算调度器。
- 「更多 → 数据与存储」只通过缓存维护与容量契约统计或清理，不扫描、不误删下载和用户数据；存储统计由 app/storage 组合各所有者的 adapter（含草稿、字体库和共享数据库文件）。
- 本地备份只走 `LocalBackupPolicy` 白名单，恢复在事务内原子替换并清空运行队列；恢复后由 app/storage 的协调器通知各模块刷新。

### 搜索与应用更新

- 搜索请求默认经过搜索调度器和限流器，协议层（formhash、POST、redirect、结果页解析）由 forum client 承担；不得重建绕过 client 的搜索 raw service。
- 应用更新使用独立的 Gitee release/checksum/download 边界，不复用论坛搜索或漫画下载队列。
