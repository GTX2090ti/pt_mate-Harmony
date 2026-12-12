# ohos-v1.2.13（2.29.9+258）代码审查

审查范围：`git diff ohos-v1.2.12..HEAD`
- 实际差异：**149 文件，+6228 / -7354**（Chief 说的 78 文件 / +5482/-796 对不上；差异主要来自 `packages/file_picker_ohos` 整包改写成 `lib/file_picker_ohos.dart` 与大量新增测试，这部分按约定跳过）
- 重点审的 5 块：hdarea 站点配置、封面链路、其他版本过滤、超时设置、图片磁盘缓存 + 站点健康刷新逐站保存

## 一句话结论

**改完再合**：功能主体（hdarea 配置、封面回退链、磁盘缓存）有测试且测试全过，但有 1 条阻断（新加的网络超时设置重启后不生效）和几条应修（懒补封面泛化、详情图探测放大、两个 hdarea 选择器与实际行结构不符）。

---

## 阻断（1 条）

### 1. 网络超时设置只在内存里生效，冷启动后被静默丢弃

- `lib/services/network/network_timeout_settings.dart:28` 定义了 `load()`，**全仓库 `lib/` 下没有任何调用点**（`grep NetworkTimeoutSettings` 共 33 处，没有 `.load()`）。
- 写入口是有的：`lib/widgets/network_timeout_settings_tile.dart:32` 调 `save()`；读入口按内存值显示：`network_timeout_settings_tile.dart:24`、`:49`（`_settings.connectSeconds / receiveSeconds`）。
- 后果：用户在设置里把「读取超时」改成 60 秒 → 本次运行生效 → 杀进程重启 → 内存回到默认 10s/15s，设置页也显示回 10/15。等于这条新功能只在单次会话内有效，且用户看到的「已保存」是假的。
- 触发条件：改任意超时值 → 冷启动 → 进设置页看数值 / 抓任意站点请求的 `receiveTimeout`。
- 为什么测试没抓到：`test/services/network/network_timeout_settings_test.dart:86-90` 自己手动 `SharedPreferences.resetStatic(); final restarted = NetworkTimeoutSettings(); await restarted.load();`，把「启动时该调 load()」这一步由测试代劳了，所以它是绿的。
- 建议改法：在 `lib/main.dart` 与 `StorageService` 初始化同一段（`main.dart:52` 之前）加 `await NetworkTimeoutSettings.instance.load();`；或在 tile 的 `initState` 里 `load().then(setState)`。补一条「不手动调 load 时 main 流程可还原」的测试不好写，退一步把 load 放在 main 里并在 note 里写明。

---

## 应修

### 2. 懒补封面从「只 U2」放开到「所有网页型站点」，缺站点级开关，且失败不做负缓存

- `lib/services/torrent_cover_service.dart:41-51`：只要 `siteType` 是 `nexusphpweb`
  /`web`、`showCover` 与 `supportTorrentDetail` 为真就返回 true。
- 调用方 `lib/widgets/torrent_list_item.dart:1051-1092`：每个 `TorrentCover` 的 `initState` 里，只要该行 `cover` 为空就 `resolve()` 一次。
- 触发条件：任何一个 NexusPHPWeb 站点（hdfans、pttime、ourbits……）的列表行没有封面（列表页布局变了、某分类无海报、`cover` 选择器没命中），用户一滚动就是一整页详情页 GET，靠 `_maxConcurrent = 2`（`torrent_cover_service.dart:21`）硬扛。
- 放大点：`_resolveInternal` 的 `catch (_) { return null; }`（`:107-108`）**不写 `_missing`**，所以网络失败/被站点限流时，这一条每次滚回来、每次重建都会重试。
- 建议改法：①站点配置加显式开关（如 `features.lazyCover`，hdarea/u2share 打开，其余默认关），把「通用判定」换成「配置判定」；②失败也写 `_missing`（带 10 分钟 TTL，别永久负缓存）。

### 3. 详情页封面探测串行 + 8s 超时，最坏情况把并发槽占满

- `lib/services/api/nexusphp_web_adapter.dart:1428-1433`（简介容器内每张图都试）、`:1510-1526`（全页豆瓣/Amazon/AniDB 兜底每张候选都试）、`:1606-1623`（`_probeImage` 单次 HEAD，send/receive 各 8s）。
- 触发条件：详情页简介里有 5~10 张早已失效的外链图（注释里自己提到过「旧 Google 相册链接」），第 2 步每张都要等满 8s 才跳到第 3 步，再叠加第 3 步的候选。最坏一条封面要 60~80s，而这期间它占着全局 2 个并发槽中的 1 个。
- 用户可见表现：列表滚动时封面「很久都不出来」，而 `_missing` 又不缓存失败（见第 2 条），体感更差。
- 建议改法：两条探测循环各加候选上限（3 张够用），`_probeImage` 的超时降到 3s；另外命中失败可在同一次解析里跳过同 host 的后续候选。

### 4. hdarea 的「置顶」「收藏」选择器与真实行结构不一致，恒为 null

- `assets/sites/hdarea.json:144` `table.torrentname > tbody > tr > img.bookmark`、`:148` `table.torrentname > img[title~="置顶|置頂"]`。
- 证据：`test/services/cover_resolution_test.dart:213-217` 捕获的真实行结构是 `table.torrentname > tbody > tr > td > img.pro_free`，即 **img 都在 `td` 里**，`tr`/`table` 的直接子元素不是 img。这两条选择器按这个结构永远匹配不到。
- 后果：不报错、静默为 null → 置顶行不显示置顶标记、已收藏种子不显示收藏标记（功能缺失，不影响列表与下载）。
- 建议改法：按同文件 `:210-212` 的写法带 `td` 一层（如 `table.torrentname > tbody > tr > td > img[title~="置顶|置頂"]`），或者用 `[title~="置顶|置頂"]` 不加层级前缀；实机找一条置顶/已收藏种子确认。

### 5. `.movie-poster-col img` 这个后代选择器在自研选择器里会被截断

- `assets/sites/hdarea.json:179-182` 详情封面选择器 `.movie-poster-col img`。
- `lib/services/api/base_web_adapter.dart:324-333`：没有 `>` 时按 `.` 切分取 `parts[1].split(' ').first` → 实际类名是 `movie-poster-col`，后面的 ` img` 被丢掉；`:649-658` 最终是 `soup.findAll('*', attrs: {'class': 'movie-poster-col'})`。
- 也就是说匹配的是「class 属性**恰好等于** `movie-poster-col` 的元素」，然后靠新加的 `_firstImageIn`（`nexusphp_web_adapter.dart:1449-1454`）从容器里取第一张图。作者显然知道会落到容器上，但这个写法有两处风险：①若线上该元素是 `class="movie-poster-col xxx"`，`attrs` 精确匹配直接不命中，配置等于没写；②命中的容器里第一张图不一定是海报。
- 建议改法：用支持原生 CSS 的前缀写法 `@@.movie-poster-col img`（`base_web_adapter.dart:361-363` 会走 `findAll(selector: cssSelector)`），实机再确认一次详情页封面。

---

## 建议

6. 「其他版本」过滤（`nexusphp_web_adapter.dart:1127-1131`、`:1167-1173`）本身是对的：`其他版本` / `其它版本` 的精确匹配和前缀匹配都加了，带「（关联资源）」后缀也能吃掉，**这一段我确认无问题**。但整条修复没有任何自动化测试，`_parseInfoRows` 又是私有方法——下次谁再改噪音列表照样会漏。建议把 label 过滤提成 `@visibleForTesting static String? normalizeInfoLabel(...)`，用捕获的 hdarea 详情 HTML 补一条断言（现在 `cover_resolution_test.dart` 只覆盖了列表行，没覆盖详情信息行）。
7. `_firstPosterFallback`（`nexusphp_web_adapter.dart:1438`）对所有站点生效，改变了详情封面的兜底顺序：原来是「简介容器 → AniDB 块」，现在中间插了一层「全页豆瓣/Amazon/AniDB 图床扫描」。U2 有 `v3:` 前缀缓存键顶着不会立刻变，但新种子的封面来源会变。要保 U2 原行为的话，把这一层限制在「站点显式配了 `detail.cover`」或加站点开关。
8. `lib/services/network/network_timeout_settings.dart:71-84` 的 `attachTo` 用拦截器改每个请求的超时，`sendTimeout` 固定 30s：WebDAV 上传大备份、`local_download_service` 下种子文件都吃这个口径（原来 WebDAV 也是 30s，`Dio()` 那条原来是无超时）。功能上可接受，但以后要传大文件还得再加一个 send 覆盖参数。

## 抽查过、未发现问题的点

- `lib/services/image_disk_cache_io.dart`：写盘用的是 tmp + rename（`:427-434`），索引 `version` 校验（`:337-342`）、孤儿文件对账与 LRU 重建（`:348-369`）、按 `fileId` 幂等删除（`:383-393`）、目录不可用时静默降级（`:259-262`）都对；`_enqueueMutation`（`:436-440`）把写操作串成队列，`get()` 内部的变更不嵌套 await 自身，没有自锁。
- `lib/services/image_http_client.dart`：L1 LRU 淘汰边界（`:349-372`）、`_pendingRequests` 合并并发、`_cacheExpiry` 对 `no-store/no-cache/max-age/Age/Expires` 的处理（`:390-440`）都合理；`clearCache/getCacheSize/removeCacheForUrl` 改成 Future 后**没有遗留调用方**（`grep` 全库无调用），不会漏 await。
- `lib/services/site_health_refresh_service.dart:116-135 + 212-233`：逐站保存走 `_refreshSingleSiteInCurrentEpoch` → `mergeHealthStatuses` 单站写入，`storage_service.dart:6180-6220` 内部有 `_healthStatusesWriteQueue` 串行 + 每次重读再合并，并发站点之间不会互相覆盖；`_recordSnapshotsQuietly` 仍在单站路径里被调用，快照没有丢。
- 超时口径迁移：qbittorrent / rutorrent / transmission / 图片 / OTA 都显式传了原有更长值（`getCacheSize` 侧 `NetworkTimeouts.downloaderReceive|imageReceive|updateDownloadReceive`），API 型适配器（mteam/rousi/unit3d/gazelle/nexusphp）拿到的是 15s，与原来的 `NetworkTimeouts.siteReceive` 一致，没有出现「统一改短」的回归。
- `assets/sites_manifest.json`：hdarea 插在 freefarm 与 hddolby 之间，只是顺带把 xingtan/zmpt 的排序理正，无重复项；`pubspec.yaml` 声明的是整个 `assets/sites/` 目录，不需要逐个登记。

## 实际验证了什么

- 读了 `git diff ohos-v1.2.12..HEAD` 的 stat 与下列文件的完整 diff/源码：`torrent_cover_service.dart`、`torrent_list_item.dart`、`cached_network_image.dart`、`nexusphp_web_adapter.dart`（详情封面 + 信息行）、`torrent_detail_page.dart`、`base_web_adapter.dart`（选择器引擎）、`image_http_client.dart`、`image_disk_cache.dart/_io.dart`、`network_timeout_settings.dart`、`network_timeouts.dart`、`site_health_refresh_service.dart`、`storage_service.mergeHealthStatuses`、`hdarea.json`、`hdfans.json`（配置口径对照）、`pubspec.yaml`。
- 跑了 4 个测试文件，**全部通过**（共 47 个用例）：
  - `test/services/cover_resolution_test.dart`（24，含 hdarea 真实列表行）
  - `test/services/network/network_timeout_settings_test.dart`
  - `test/services/image_cache_test.dart`（23，含磁盘/内存/过期/Cookie 隔离）
  - `test/services/site_health_refresh_service_test.dart`
  - 工具链：`D:\HarmonyDev\flutter_flutter_350\bin\flutter.bat`（与 `ohos/local.properties` 的 `flutter.sdk` 一致）
- **没做**：真机验证、连线上 hdarea 抓详情页 HTML。所以第 5 条（class 是否带多个类名）与第 4 条（置顶/收藏标记）是**按代码里捕获的行结构做的静态推断**，需要实机或抓到详情页 HTML 才能定论。第 1 条是静态事实（无调用点），不需要实机。