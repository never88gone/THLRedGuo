# 糖葫芦Haw（THLRedLook）外部数据源接入指南

本文档面向外部开发者，介绍如何按照本项目**全端统一**的 **CatPawOpen / CatVodOpen Spider** 协议编写基于 App 抓包（JSON API）的自定义 `.js` 短剧数据源插件，并将其导入客户端运行、调试与排错。

> [!IMPORTANT]
> 本仓库内置且仅允许包含官方规范短剧源 `assets/sources/hongguo.js`。外部自制或第三方站源请勿提交至本开源仓库，可通过客户端运行时导入机制在本地设备沙箱加载使用。

---

## 一、统一运行环境与能力边界

应用在设备端直接运行插件脚本，无任何中转服务器。Flutter 端与 Apple tvOS 端已对齐为同一套 JS 沙箱与协议行为：

| 运行端 | JS 引擎 | 支持导入方式 | 运行限制与环境说明 |
| :--- | :--- | :--- | :--- |
| **Android / Windows**（Flutter） | QuickJS (`flutter_js`) | 本地 `.js` 文件、HTTP/HTTPS URL、粘贴源码 | `fetch` 默认超时 `12s`、上限 `30s`，单个响应 ≤ `2MB`；`home`/`category`/`detail` 单次调用超时 `40s`，`search`/`play` 为 `60s`；`console.*` 被静默丢弃 |
| **iOS / macOS**（Flutter） | Apple `JavaScriptCore` | 本地 `.js` 文件、HTTP/HTTPS URL、粘贴源码 | 与 Android / Windows 相同 |
| **Apple tvOS** | Apple `JavaScriptCore` | HTTP/HTTPS URL 导入 | 每次 `spider.*` 调用（含其中全部 `fetch`）总超时 `15s`；`fetch` 默认超时 `10s`、上限 `12s`，且为同步阻塞执行（`Promise.all` 实际串行）；`console.*` 输出到系统日志（Xcode 控制台） |
| **HarmonyOS NEXT** | ArkTS 原生桥接 | 暂未开放外部源导入 | 当前版本仅运行内置官方源 |

> [!TIP]
> 为同时兼容所有端，请按最严格的 tvOS 预算设计：一次调用内的请求总耗时控制在 `15s` 以内，单个请求 `timeoutMs` 不超过 `12000`。

> [!NOTE]
> 全端均面向 App 抓包 JSON 接口设计：**沙箱内统一不提供 HTML DOM 解析器（无 `html.parse`）、无 Node/浏览器全局库（如 `Buffer`、`crypto`、`URL`、`atob`/`btoa`、`setTimeout`、`require`）**。若极少数接口字段夹带富文本标签，直接使用纯 JS 正则（如 `.replace(/<[^>]+>/g, "")`）清洗即可；若需要签名或 Base64，请将纯 JS 实现内联在插件内部。

### 通用能力 vs 官方源专属能力

外部自定义插件可完整实现并使用的核心功能：

- 首页分类导航：`home`
- 分类目录分页：`category`
- 关键词搜索：`search`
- 剧集详情与分集提取：`detail`
- 播放直链与请求头解析：`play`

Flutter 端下载外部源剧集时，会重新走一遍 `play()` 并使用其返回的 `url` 与 `header`，因此 `play()` 返回的请求头需同时满足在线播放与下载。

以下能力在客户端侧绑定了内置官方源校验或固定路由，**外部源无法直接启用**：

- **账号与社交互动**（`accountRequest` / `accountParse`）：客户端校验脚本 SHA-256 需与内置官方源一致。
- **弹幕**（`danmaku`）：Flutter 与 tvOS 均仅在官方源剧集下开放。
- **发现页榜单 / 搜索建议 / 推荐流 / 多季聚合**（`rankingBoards`、`rankings`、`suggestions`、`feed`、`seriesSeasons`）：在 Flutter 端固定路由至内置官方源，不对外源开放。
- **推荐频道**（`recommendations`）：Flutter 首页仅在官方源下显示推荐入口；tvOS 桥接层会把请求转发给当前激活源的 `spider.recommendations(category, page)`，外部源未实现时该页加载失败。

---

## 二、脚本基础结构与导出要求

一个合法的外部数据源插件为**单个自包含 UTF-8 `.js` 文件**。客户端通过全局变量 `spider` 调用业务接口，因此必须在顶层声明 `spider`；CommonJS 导出仅用于 Node.js 本地自测，客户端不会读取 `module.exports`：

```javascript
const meta = {
  id: "my_source",            // 必填：唯一标识，建议只用小写字母、数字和下划线（不能含 ":"），切勿使用 "hongguo"
  name: "示例短剧源",          // 必填：客户端显示的站源名称
  version: "1.0.0",           // 建议：语义化版本号 x.y.z（当前仅用于展示）
  description: "外部示例源",   // 可选：站源简介
  features: ["search"]         // 可选：必须写在同一行；声明了但不含 "search" 时客户端会关闭该源的搜索
};

// 生命周期与业务接口（详见第三节）
async function init(ext) { return true; }
async function home(filter) { /* ... */ }
async function category(tid, pg, filter, extend) { /* ... */ }
async function detail(id) { /* ... */ }
async function play(flag, id, flags) { /* ... */ }
async function search(wd, quick, pg) { /* ... */ }

var spider = {
  meta: meta,
  init: init,
  home: home,
  category: category,
  detail: detail,
  play: play,
  search: search
};

if (typeof module !== "undefined" && module.exports) {
  module.exports = spider;
}
```

### 元数据与文件硬性规则

1. **`meta` 必须放在文件最前面，且为源码字面量**：Flutter 端导入时用正则取源码中**第一处** `id: "..."`、`name: "..."`、`version: "..."`、`description: "..."` 与 `features: [...]`。该正则不区分键名前缀，`vod_id:`、`type_id:`、`vod_name:`、`type_name:` 等也会命中，所以 `meta` 之前不能出现任何含这些键的对象字面量。**不要用变量拼接、混淆或动态生成 `meta`**，否则导入会提示「无法识别该脚本的元数据定义」。
   - Flutter 端只读取上述 5 个字段，`author`、`icon`、`type`、`requiresAuth` 写了也不会生效；
   - 未声明 `features` 时默认为 `["search", "categories"]`；`features` 数组跨行书写时无法识别，同样回落为默认值。
2. **顶层代码不要发起请求或依赖宿主对象**：tvOS 导入时会在一个没有 `fetch` 的空白 JS 环境中执行整个脚本以读取 `spider.meta`；顶层只做声明，请求一律放进业务函数。
3. **文件命名与大小限制**：
   - 文件名必须以 `.js` 结尾，长度不超过 180 字符，禁止包含路径分隔符或 `< > : " | ? *` 等非法字符；粘贴源码导入时，「文件名」输入框也必须填写带 `.js` 后缀的名字；
   - **文件名请与 `meta.id` 保持一致（如 `my_source.js`）**：tvOS 依据「文件名去掉 `.js` 等于 `meta.id`」来自动激活新导入的源，不一致时会退回激活官方源；
   - 通过 URL 导入时，URL 路径须以 `.js` 结尾（tvOS 直接使用路径最后一段作为文件名，非 `.js` 文件不会被扫描）；Flutter 端限制单文件 **≤ 4 MB**、响应状态码 `200–299`、UTF-8 编码、拉取超时 `15 秒`。
4. **更新与覆盖规则**：
   - 同一 `meta.id` 重新导入会直接覆盖，不比较 `version`；
   - 更新时请沿用同一文件名。若换了文件名，旧文件仍留在数据源目录，下次启动扫描时两个同 `id` 文件谁生效不确定；
   - `hongguo` 为内置官方源保留 ID，客户端启动时会用安装包内置版本覆盖低版本同名源。
5. **不要依赖 `init()`**：Flutter 端不会调用 `spider.init`；tvOS 在创建运行环境后以 `spider.init({})` 调用一次但不等待其完成。设备注册、Token 获取等前置工作应在业务函数内按需懒加载。
6. **导入后的激活**：Flutter 端导入成功后不会自动切换到新源（仅在当前没有可用源时自动选中），需在数据源列表中手动启用；tvOS 默认自动激活新导入的源（受上述文件名规则约束）。

---

## 三、核心接口规范

### 1. `home(filter)` — 获取首页分类

```javascript
async function home(filter) {
  return {
    class: [
      { type_id: "sweet", type_name: "都市甜宠" },
      { type_id: "ancient", type_name: "古装" }
    ],
    filters: {}
  };
}
```

- 每个分类对象必须包含非空的 `type_id` 与 `type_name`；`filter` 对外部源固定为 `false`，`filters` 当前不会被使用。
- **「全部」分类**：Flutter 端会在外部源分类前自动插入一条「全部」，其 `tid` 为空字符串 `""`；tvOS 不插入，只显示脚本返回的分类。因此脚本**不要再自行返回名为「全部」的分类**（否则 Flutter 会出现两个「全部」），并让 `category("")` 返回全部剧目。
- 若 `class` 为空，双端都兜底显示一条 `id: "all"`、`name: "全部"` 的分类，此时 `category` 会收到 `"all"`。建议至少返回 1 个有效分类。

---

### 2. `category(tid, pg, filter, extend)` — 分类列表分页

- **入参**：
  - `tid` (`string`)：对应 `home()` 返回的 `type_id`；Flutter 端选中「全部」时为空字符串 `""`。
  - `pg` (`number`)：页码，从 `1` 开始。
  - `filter` (`boolean`)：固定为 `false`。
  - `extend` (`object`)：Flutter 端为 `{}`，tvOS 为 `{ initialBatch: 12 }`。外部源请忽略该参数。
- **返回结构**：

```javascript
async function category(tid, pg, filter, extend) {
  const page = Math.max(1, Number(pg) || 1);
  // 请求 App 列表接口并映射 items...
  const hasMore = items.length >= 20;

  return {
    page: page,
    pagecount: hasMore ? page + 1 : page,
    hasMore: hasMore,
    limit: 20,
    total: 0,
    list: items
  };
}
```

- **分页判定规则**：双端统一优先读取布尔字段 `hasMore`；若未返回 `hasMore`，则回退比较 `page < pagecount`。同时返回准确的 `hasMore` 与 `pagecount` 最稳妥。

---

### 3. `search(wd, quick, pg)` — 关键词搜索

- **入参**：
  - `wd` (`string`)：搜索关键词。
  - `quick` (`boolean`)：是否为快速搜索（通常为 `false`）。
  - `pg` (`number`)：页码，从 `1` 开始。
- **返回结构**：与 `category` 相同（亦兼容直接返回数组 `[...]`）：

```javascript
async function search(wd, quick, pg) {
  const keyword = String(wd || "").trim();
  const page = Math.max(1, Number(pg) || 1);
  if (!keyword) {
    return { page: page, pagecount: page, hasMore: false, limit: 20, total: 0, list: [] };
  }
  // 请求 App 搜索接口并映射 list...
  return {
    page: page,
    pagecount: hasMore ? page + 1 : page,
    hasMore: hasMore,
    limit: 20,
    total: items.length,
    list: items
  };
}
```

---

### 4. 通用剧集卡片模型（`VodItem`）

`category`、`search`、`detail` 返回列表中的剧目对象采用统一字段（CatVod / CatPaw 契约）：

| 字段名 | 类型 | 必填 | 说明 |
| :--- | :--- | :---: | :--- |
| `vod_id` | `string` | ✅ | 剧集在当前数据源内的唯一 ID（客户端内部会自动拼接 `<meta.id>:` 前缀实现多源隔离）。**不能包含 `:` 和 `_`**：客户端会按 `:` 截取最后一段；Flutter 端打开详情时，若 ID 含 `_` 且不是纯数字，会只取最后一个 `_` 之后的部分 |
| `vod_name` | `string` | ✅ | 剧集名称 |
| `vod_pic` | `string` | 推荐 | 海报图片 URL（推荐 `https://`，`//` 开头会自动补全 `https:`） |
| `vod_remarks` | `string` | 推荐 | 卡片角标/状态（如 `"全80集"`、`"更新至12集"`）。若未传 `vod_episodes`，客户端会从该字段正则提取首个数字作为总集数 |
| `vod_episodes` | `number` | 可选 | 精确总集数（整数） |
| `vod_content` | `string` | 可选 | 剧情简介 |
| `vod_category` | `string` | 可选 | 所属分类展示名 |
| `vod_tag` / `tags` | `string \| string[]` | 可选 | 题材标签，支持逗号分隔字符串 `"都市,甜宠"` 或数组 `["都市", "甜宠"]`；Flutter 端会过滤掉 `vip`、`付费`、`付费短剧`、`vip专享` 标签 |
| `vod_year` | `string` | 可选 | 年份或预计上线时间文案 |
| `vod_heat` / `vod_views` | `string` | 可选 | 热度或播放量展示文案 |
| `vod_release_status` | `string` | 可选 | 设为 `"upcoming"` 时代表「待上线」，即使分集为空也不会触发缺集报错 |
| `vip` | `boolean` | 可选 | 外部源剧目为 `true` 时，详情页显示「VIP 内容」 |

---

### 5. `detail(id)` — 剧集详情与选集列表

- **入参 `id`**：双端已统一剥离 `<meta.id>:` 前缀，固定传入原始纯净剧集 ID（即脚本自己在列表返回的 `vod_id`）。
- **返回结构**：

```javascript
async function detail(id) {
  const seriesId = String(id || "").trim();
  // 请求 App 详情接口...
  const episodes = [
    "第1集$ep_id_or_url_1",
    "第2集$ep_id_or_url_2"
  ];

  return {
    list: [
      {
        vod_id: seriesId,
        vod_name: "短剧标题",
        vod_pic: "https://cdn.example.com/cover.jpg",
        vod_content: "剧情简介...",
        vod_remarks: "全" + episodes.length + "集",
        vod_episodes: episodes.length,
        vod_play_from: "默认线路",
        vod_play_url: episodes.join("#")
      }
    ]
  };
}
```

- **`vod_play_url` 编码规则**：
  - 单条线路内的多集用 `#` 分隔；每一集格式为 `分集标题$播放标识或直链`。
  - **字符禁忌**：分集标题与播放标识（或 URL）中**禁止包含 `$`、`#`、`$$$`**（tvOS 按 `$` 拆分时仅取第 2 段，标识中含 `$` 会被截断）。
  - **播放标识格式建议（避免双端入参不一致）**：Flutter 端在调用 `play()` 前，若分集标识既不是 `http(s)://` 链接，也不包含 `/` 或 `_`，会自动在其前面拼接 `${seriesId}_`（例如 `第1集$1001` 会变成 `seriesId_1001`），而 tvOS 会原样传入 `1001`。为保持双端收到完全一致的 `id`，**请给分集标识带上 `_` 或 `/`（如 `${seriesId}_${epId}`、`ep_${epId}`），或直接填完整 `http(s)://` 地址**。
  - 若有多条线路用 `$$$` 分隔，双端统一默认读取**第一条**线路（建议主推稳定线路放首位或只返回单线路）。
  - 若第三方非官方源存在试看/VIP 集数限制，可附带整型字段 `accessible_count`（前多少集非 VIP；**当前仅 Flutter 端生效**，tvOS 端暂不标记单集 VIP）。

---

### 6. `play(flag, id, flags)` — 获取真实播放流

- **入参**：
  - `flag` (`string`)：Flutter 端固定传 `"flag"`，tvOS 端固定传 `""`；**不要依赖 `flag` 判断线路**。
  - `id` (`string`)：来自 `vod_play_url` 中 `$` 之后的标识或 URL；当未携带分集信息或异常恢复重试时，双端可能传入 `${seriesId}_${epIndex}`（`epIndex` 从 `1` 开始）。
  - `flags` (`Array<object>`)：附加参数数组，可能包含 `quality`（期望清晰度，如 `1080`）、`seriesId`（纯净剧集 ID）、`avoidUrl`（换线/重试时需避开的失败直链）。**双端拆包方式不同**：Flutter 为 `[{ quality, seriesId }, { avoidUrl }]`，tvOS 为 `[{ quality, seriesId, avoidUrl }]`，请合并数组中所有对象再取值：
    ```javascript
    const opts = Object.assign({}, ...(Array.isArray(flags) ? flags : []));
    ```
- **返回结构**：

```javascript
async function play(flag, id, flags) {
  const target = String(id || "").trim();
  if (!target) {
    return { parse: 0, url: "", header: {}, error: "MISSING_EPISODE" };
  }

  // 根据 target 解析或请求真实视频流 URL...
  return {
    parse: 0, // 必须为 0（直链播放，客户端不做网页嗅探）
    url: "https://media.example.com/path/video.m3u8",
    header: { // 亦兼容 headers；所有键和值必须为字符串
      "User-Agent": "okhttp/4.12.0",
      "Referer": "https://api.example.com/"
    },
    quality: 1080,            // 可选：当前清晰度数值（如 1080 / 720）
    qualities: [1080, 720],   // 可选：支持清晰度列表（正整数数组）
    expiresAt: 0,             // 可选：直链过期时间戳（Unix 毫秒，如 Date.now() + 300000；用于预加载过期自动重取）
    mediaBytes: 0,            // 可选：视频字节大小
    decryptionKey: ""         // 可选：如有 CENC/AES 解密，须为 32 位十六进制字符（不加密留空 ""）
  };
}
```

- **注意事项**：
  - 返回 `url` 必须为可直接拉流的真实 `http://` 或 `https://` 视频地址（`.mp4`、`.m3u8` 等）；请勿返回含 `example.com` 的测试占位域名（tvOS 会显式拒收）。
  - `decryptionKey` 非空时，Flutter 端会严格校验 `/^[0-9a-f]{32}$/`（忽略大小写），格式非法会直接报错；不加密请留空 `""`。
  - **重试与兜底机制**：Flutter 端在 `play()` 返回空 `url` 或抛出 `code === "MISSING_EPISODE"` 时，会自动尝试用 `${seriesId}_${epIndex}` 或重新调用 `detail(seriesId)` 刷新分集标识后再重调一次 `play()`；若分集标识本身是 `.mp4`/`.m3u8` 直链，Flutter 失败时会尝试直接播放该直链（不带自定义 header），但 tvOS 不会兜底，因此 `play()` 仍应始终返回完整 `{ parse: 0, url, header }`。
  - 无法获取有效地址时，请返回 `{ parse: 0, url: "", header: {}, error: "错误码" }` 或抛出带 `err.code` 与可读提示的 `Error`。

---

## 四、沙箱内置能力、多实例隔离与运行约束

### 1. 全局网络请求：`fetch(url, options)`

所有网络请求**必须使用全局 `fetch`**（客户端会代理该调用，记录数据源诊断并做超时/取消控制）：

```javascript
const resp = await fetch("https://api.example.com/v1/drama/list", {
  method: "POST",
  headers: {
    "Content-Type": "application/json",
    "User-Agent": "okhttp/4.12.0"
  },
  body: JSON.stringify({ page: 1 }),
  timeoutMs: 10000,   // 可选（Flutter 默认 12000ms、上限 30000ms；tvOS 默认 10000ms、上限 12000ms）
  redirect: "follow"  // 可选："follow" 或 "manual"（仅 Flutter 端支持 "manual"，tvOS 始终自动跟随重定向）
});
```

- **返回值字段**：
  - `resp.status` (`number`)：HTTP 状态码
  - `resp.ok` (`boolean`)：`200 <= status < 300`
  - `resp.headers` (`object`)：响应头键值对，**所有 Header 键名在双端均统一转为小写**（如 `resp.headers["set-cookie"]`、`resp.headers["content-type"]`）
  - `resp.body` (`string`)：响应原始文本（双端均支持）
  - `await resp.text()` / `await resp.json()`：异步文本与 JSON 读取方法
- **双端行为差异与注意事项**：
  - **JSON 解析容错**：响应非合法 JSON 时，Flutter 的 `resp.json()` 会静默返回 `{}`，而 tvOS 会抛出异常；建议统一先取 `const text = await resp.text()`，再自行 `try { JSON.parse(text) } catch` 处理。
  - **错误行为**：DNS、连接失败、超时、取消或响应超限等传输层故障会直接 `reject(Error)`（携带 `err.code`）；HTTP `4xx` / `5xx` 会正常 `resolve`，需自行判断 `resp.ok` 或 `resp.status` 并返回明确异常。
  - **无自动 Cookie 持久化**：双端宿主均不维护浏览器式自动 Cookie 容器（tvOS 显式禁用 `httpShouldHandleCookies`）。若上游接口依赖临时会话 Cookie，需脚本自行从 `resp.headers["set-cookie"]` 提取并在后续请求头中手动附带 `Cookie`。
  - **响应体积与 `GET`/`HEAD` 约束**：Flutter 端限制外部源单次响应正文 **≤ 2 MB**（超限会直接失败），请控制分页条数（推荐每页 15–30 条）；`GET` 与 `HEAD` 请求不会发送 `body`。

### 2. 长整数精度保护

App 抓包接口常见 19 位雪花 ID（超出 JavaScript `Number.MAX_SAFE_INTEGER` 安全范围）。双端沙箱的 `JSON.parse` 均内置了长整数字符串化补丁，会自动将 `>= 15` 位的裸数字字面量转为字符串；业务代码请全程以 `String(...)` 透传 ID，切勿做 `Number(id)` 强转。

### 3. 多运行实例隔离（不要跨接口共享内存缓存）

> [!WARNING]
> Flutter 端通过 `CatPawRuntimePool` 按业务域（`catalog`、`search`、`detail`、`playback`）维护**彼此隔离的多个 JS 运行时实例**，且取消请求或切换状态时会随时销毁并重建实例。

- **`play()` 绝对不要依赖 `detail()` 写入模块全局变量或 `Map` 的缓存**：在 Flutter 端，`detail()` 跑在 `detail` 实例里，`play()` 跑在 `playback` 实例里，两者内存完全不互通；
- 正确做法：把 `play()` 所需的最小标识（如剧集 ID、分集 ID、视频 key 或直链）编码到 `vod_play_url` 中 `$` 之后，让 `play()` 仅靠入参 `id` 和 `flags` 就能独立完成取流；
- 同样，若站点需要访客 Token / 临时签名会话，应在每个需要它的业务入口内按需懒加载初始化，不要假设前一个接口已经初始化过全局状态。

### 4. 错误码规范与取消感知

- **结构化错误码**：在 `play()` 返回 `{ parse: 0, url: "", header: {}, error: "CODE" }`，或抛出带 `err.code` 属性的 `Error`（格式需符合 `/^[A-Za-z0-9_.-]{1,64}$/`），客户端诊断系统会自动识别常见错误码：
  - `MISSING_EPISODE`：分集编号缺失（Flutter 端收到后会自动触发重新调用 `detail()` 刷新分集重试）
  - `NO_STREAM` / `NO_STREAM_URL` / `MISSING_MODEL`：未获取到可用视频流
  - `HTTP_403` / `HTTP_429` / `BUSINESS_REJECTED` / `MEDIA_URL_EXPIRED` / `INVALID_RESPONSE`：上游风控、限流、过期或数据结构异常
- **取消感知**：用户快速切页或切换选集时，宿主会将全局标记 `globalThis.__hongguoCancelled` 置为 `true` 并中断正在进行的 `fetch`。若脚本内有翻页或重试循环，建议每次迭代前检查 `if (globalThis.__hongguoCancelled) break;`。

---

## 五、登录、个人中心与互动接口机制（JS 侧契约与权限边界）

在本项目中，**账号登录、个人中心同步（追剧/历史/进度/预约）与社交互动（点赞/关注/评论）的全部协议构造与响应解析逻辑同样位于 JS 中**，通过以下两个方法对外暴露：

- `spider.accountRequest(action, payload)`（异步）：构造单次 HTTP 请求指令 `{ url, method, headers, body }`；
- `spider.accountParse(action, body)`（同步）：将原生宿主发完请求后拿到的原始 JSON 文本解析为客户端标准模型，或在业务拒收时抛出约定错误码。

### 1. 为什么采用“JS 构造/解析 + 原生发请求”分离架构？

出于凭据安全隔离要求，**JS 沙箱永远不直接接触、保存或读取用户的登录 Cookie**：

1. **JS 负责无状态协议构造**：前端业务需要查追剧或同步进度时，宿主调用 `spider.accountRequest(action, payload)`；
2. **原生宿主接管 HTTP 请求与 Cookie 注入**：客户端校验请求域名在业务白名单内后，直接由 Native `HttpClient` / `URLSession` 发起请求，并从系统安全存储区注入用户会话 `Cookie`；
3. **JS 负责结果解析**：原生把响应正文 `body` 传回 `spider.accountParse(action, body)`，产出统一结构数据；
4. **普通接口登录态感知**：若用户在已登录状态下执行普通 `search` / `category` / `detail`，宿主会向 JS 全局注入只读标记 `globalThis.__hongguoAccountActive`，并在命中白名单域名 `fetch` 时自动附带登录态 Cookie。

### 2. 核心 `action` 协议清单

| 分类 | `action` 名称 | `accountParse` 标准返回结构 |
| :--- | :--- | :--- |
| **登录认证** | `qr` | `{ token, qrUrl, expiresAt }` |
| | `poll` | `{ status, redirect }` |
| | `phoneCode` | `{ valid: true, retryAfter }`（触发验证时返回 `{ rejected: true, errorCode, verification }`） |
| | `phoneSms` | `{ valid: true }`（或同上返回 `verification` 挑战结构） |
| | `profile` / `webInfo` | `{ id, bizUserId, encodeUserId, nickname, avatar }` |
| **追剧与历史** | `favorites` / `history` / `progressGet` / `libraryDetails` / `libraryDetail` | `{ items: [{ id, title, cover, description, episodes, updatedAt, ... }] }` |
| | `favoriteUpdate` / `progressUpdate` | `{ valid: true }` |
| **新剧预约** | `subscribeList` | `{ items: [...], hasMore, nextOffset, sessionId, onlineTotalCount, offlineTotalCount }` |
| | `subscribeAction` / `subscribeDelete` | `{ valid: true, isOnline?, needPopup? }` |
| **社交互动** | `socialDetail` | `{ id, episodes: [{ id, number, liked, count }], onlineSubscribed, isOnline, contentType, itemType }` |
| | `likeUpdate` / `creatorFollow` | `{ valid: true }` |
| | `commentList` / `commentReplyList` | `{ total, hasMore, cursor, list: [...] }` |
| | `creatorList` / `followingCreators` / `creatorWorks` / `likedVideos` / `creatorProfile` | `{ creators / items / creator, hasMore?, nextCursor?, nextOffset? }` |

- **约定异常码**：当上游返回业务拒收或风控挑战时，`accountParse` 通过抛出特定前缀字符串通知客户端 UI 做对应引导：
  - `ACCOUNT_BUSINESS_<code>`：上游业务错误码（如 `-1`、`101144`、`103012`）
  - `ACCOUNT_CHALLENGE_REQUIRED` / `ACCOUNT_SECONDARY_VERIFICATION_REQUIRED`：需人机验证或二次风控验证

### 3. 外部导入插件的权限边界（重点）

> [!CAUTION]
> **仅通过客户端导入 `.js` 插件**（不改客户端源码重新编译）：**无法启用**上述 `accountRequest` / `accountParse` 账号与个人中心能力！

- **Flutter 端**（`CatPawJsRuntime`）：调用 `accountRequest`、`accountParse` 及业务域名自动注入 Cookie 前会严格校验 `_trustedAccountSource`，要求 `meta.id === "hongguo"` 且脚本字节的 **SHA-256 必须与安装包内置的 `assets/sources/hongguo.js` 完全一致**；
- **tvOS 端**（`NativeBridge`）：`accountRequest` 与 `accountParse` 直接固定加载构建期内置的 `BuiltInHongguoJSContent`，不会派发给外部导入插件。

因此：
- 若你制作**免登录、面向大众导入的外部数据源 `.js` 插件**：只需实现第三节的 `home` / `category` / `search` / `detail` / `play` 即可，个人追剧收藏与观看记录全部由客户端在本地存储与管理；
- 若你基于本仓库**二次开发自有客户端与站源系统**：可参照本节 `accountRequest` / `accountParse` 的分离契约实现自有站点接口，并同步调整客户端侧的信任源校验及允许登录域名白名单（Flutter `HongguoAccountSession.businessUrl` 与 tvOS `HongguoAccountVault.businessURL`）。

---

## 六、本地调试与导入验证流程

### 1. 用 Node.js 在本地模拟宿主沙箱快速验证

在导入客户端前，可用本地 Node.js 跑通全流程校验。以下脚本同时模拟了**Flutter 正则元数据提取**、**tvOS 无 `fetch` 顶层加载**、**长整数字符串化**以及**多实例隔离（`detail` 与 `play` 分别运行在独立沙箱）**：

```javascript
// debug_source.mjs —— 用法：node debug_source.mjs ./my_source.js
import fs from "node:fs";
import vm from "node:vm";

const scriptPath = process.argv[2];
const code = fs.readFileSync(scriptPath, "utf8");

// 1. 预检 Flutter 端正则元数据提取（确保 meta 位于顶部且未被其他键抢占）
const idMatch = code.match(/id:\s*["']([^"']+)["']/);
const nameMatch = code.match(/name:\s*["']([^"']+)["']/);
if (!idMatch || !nameMatch) throw new Error("正则提取 meta.id / meta.name 失败");
console.log("regex meta:", { id: idMatch[1], name: nameMatch[1] });

// 2. 预检 tvOS 空白沙箱顶层加载（不含 fetch / console）
vm.runInNewContext(code, {});

const createSpiderInstance = () => {
  const sandbox = {
    console,
    fetch: async (url, opts = {}) => {
      const res = await fetch(url, {
        method: opts.method || "GET",
        headers: opts.headers || {},
        body: opts.method && !["GET", "HEAD"].includes(opts.method.toUpperCase()) ? opts.body : undefined,
        redirect: opts.redirect || "follow",
        signal: AbortSignal.timeout(Math.min(12000, opts.timeoutMs || 10000)),
      });
      const body = await res.text();
      const headers = {};
      for (const [k, v] of res.headers.entries()) headers[k.toLowerCase()] = v;
      return {
        status: res.status,
        ok: res.ok,
        headers,
        body,
        text: async () => body,
        json: async () => sandbox.JSON.parse(body),
      };
    },
  };
  sandbox.globalThis = sandbox;
  vm.createContext(sandbox);
  // 注入与双端一致的长整数保护补丁
  vm.runInContext(`
    (function() {
      var nativeParse = JSON.parse;
      JSON.parse = function(text, reviver) {
        if (typeof text === 'string' && /\\d{15,}/.test(text)) {
          text = text.replace(/"(?:\\\\.|[^"\\\\])*"|-?[1-9]\\d{14,}/g, function(m) {
            return m[0] === '"' ? m : '"' + m + '"';
          });
        }
        return nativeParse(text, reviver);
      };
    })();
  `, sandbox);
  vm.runInContext(code, sandbox);
  if (!sandbox.spider) throw new Error("未在顶层声明全局 spider 对象");
  return sandbox.spider;
};

const run = async () => {
  const catalogSpider = createSpiderInstance();
  const homeRes = await catalogSpider.home(false);
  console.log("home classes:", homeRes.class?.length, homeRes.class?.[0]);

  const catRes = await catalogSpider.category("", 1, false, {});
  console.log("category('') count:", catRes.list?.length, "first:", catRes.list?.[0]);

  const firstId = String(catRes.list?.[0]?.vod_id || "");
  if (!firstId) throw new Error("category 未返回任何剧集");
  if (/[:_]/.test(firstId) && !/^\d+$/.test(firstId)) {
    console.warn("警告：vod_id 含 ':' 或 '_'，可能导致详情 ID 被截断:", firstId);
  }

  // 使用独立实例测 detail 与 play，模拟 Flutter CatPawRuntimePool 隔离
  const detailSpider = createSpiderInstance();
  const detailRes = await detailSpider.detail(firstId);
  const vod = detailRes.list?.[0] || detailRes.vod;
  console.log("detail:", vod?.vod_name, "play_from:", vod?.vod_play_from);

  const firstEp = (vod?.vod_play_url || "").split("$$$")[0].split("#")[0] || "";
  const playTarget = firstEp.includes("$") ? firstEp.split("$")[1] : firstEp;
  const playSpider = createSpiderInstance();
  const playRes = await playSpider.play("flag", playTarget, [{ quality: 1080, seriesId: firstId }]);
  console.log("play:", playRes);

  const searchSpider = createSpiderInstance();
  const searchRes = await searchSpider.search("总裁", false, 1);
  console.log("search count:", (Array.isArray(searchRes) ? searchRes : searchRes.list)?.length);
};

run().catch((err) => {
  console.error("校验失败:", err);
  process.exit(1);
});
```

### 2. 在客户端中导入测试与日志诊断

- **Flutter 客户端**（Android / iOS / Windows / macOS）：
  - 打开 **设置 -> JS 数据源插件管理**；
  - 选择 **本地文件导入**、**「网络订阅导入」** 或 **「粘贴插件源码导入」**；
  - 导入完成后在列表中**手动点选启用**该数据源，返回首页即可生效；
  - 若需排查网络请求、HTTP 状态码或报错堆栈，可打开 **设置 -> 网络与数据源诊断** 查看实时请求记录（注意 Flutter 端 `console.log` 不输出，主要依赖诊断日志与异常消息）。
- **Apple tvOS 客户端**：
  - 可在本机启动临时静态 HTTP 服务（如 `python3 -m http.server 8080`）托管 `<meta.id>.js` 文件；
  - 在 tvOS 端进入 **设置 -> 站源管理 -> 网络链接导入**，输入 `http://<局域网IP>:8080/my_source.js` 拉取并自动激活；
  - 排查问题可查看 **设置 -> 站源管理 -> 数据源诊断**，或在 Xcode 连接 Apple TV / 模拟器时查看控制台输出的 `🎬 [CatPawOpen JS:<sourceId>]` 日志。

### 3. 常见问题排查清单

- **导入提示「无法识别该脚本的元数据定义」**：检查 `meta` 是否位于文件最前面且使用未混淆的字面量 `id: "..."`、`name: "..."`；确认粘贴导入时文件名已带上 `.js` 后缀。
- **元数据识别串位（显示了 `vod_id` 或其他字段的值）**：说明文件顶部在 `meta` 之前出现了包含 `id:` / `name:` 的代码，将 `meta` 块移到文件最开头即可。
- **导入成功但首页看不到搜索入口**：检查 `meta.features` 是否写在了多行，或声明了数组却漏写了 `"search"`。
- **Flutter 首页出现两个「全部」分类**：移掉 `home()` 返回的「全部」分类，并在 `category("")` 中直接返回全部剧目即可。
- **导入成功但列表为空或一直加载**：确认 `home()` 返回 `class` 数组中字段名为 `type_id` / `type_name`，且 `category()` 返回对象的数组键名为 `list`。
- **只有第一页能看，滑到底部不加载下一页**：检查 `category()` / `search()` 是否返回 `hasMore: true`（或 `pagecount > page`）。
- **点开详情报错或提示找不到剧集**：检查 `vod_id` 是否包含了 `:` 或非纯数字的 `_`（会被 Flutter 端截取最后一段）。
- **`detail()` 正常但点播时 `play()` 拿不到数据或找不到缓存**：Flutter 端 `detail` 与 `play` 在不同 JS 运行时实例中执行，内存不共享；另外检查分集标识是否因缺少 `_`/`/` 被 Flutter 自动拼上了 `${seriesId}_` 前缀。
- **视频能解析但播放器报错打不开**：通过抓包对比 App 客户端播放请求头，在 `play()` 返回的 `header` 对象中补齐 `User-Agent`、`Referer` 等必需头信息；确认 `decryptionKey` 要么为空要么为 32 位十六进制字符，且 `url` 不含 `example.com`。
- **tvOS 能跑但加载很慢或直接超时**：检查单次业务调用内是否串行发起了多次 `fetch` 导致总耗时超过 `15s`（tvOS 中 `fetch` 为同步阻塞，无法靠 `Promise.all` 并发提速）。
