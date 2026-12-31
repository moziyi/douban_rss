# douban_rss

把个人 RSS 订阅源转换成博客可调用的 timeline JSON API。**RSS 地址不在仓库或代码中硬编码**，运行时通过 `FEED_URL` 环境变量配置。

**分层原则**：MoonBit core 保持纯函数、无 I/O；WASM 只做字符串→字符串转换；宿主（Node.js）独占网络、缓存与 HTTP 响应。测试样本个人标识已脱敏；遵循 FDD 红→绿，禁止绕过或修改测试通过验证。

## 配置

启动前必须提供 `FEED_URL`（仅接受 `https://` URL），未配置或非 HTTPS 时服务立即报错退出，不使用内置默认地址：

```sh
cp .env.example .env      # 填写自己的 FEED_URL
set -a; source .env; set +a
npm start                 # http://127.0.0.1:8787/api/timeline
```

可选环境变量：`PORT`（默认 `8787`）、`HOST`（默认 `127.0.0.1`）。程序化调用可通过 `createTimelineHandler({ feedUrl })` 传入；请求参数中的 URL 一律忽略（防 SSRF）。

## 已实现功能

### 1. MoonBit core（`xml.mbt`、`date.mbt`、`timeline.mbt`）

入口：`rss_to_timeline(xml : String, source_url : String) -> String`，对相同输入恒定输出合法 JSON。

- **RSS 子集解析**：定位 `<channel>...</channel>`，仅从首个 `<item` 之前的头部取频道标题；按文档顺序遍历所有 `<item>...</item>` 块，支持带属性的开标签。
- **字段提取**（每个 item 9 个字段）：
  | 字段 | 来源与规则 |
  |---|---|
  | `id` | `guid` 最后一个 `/` 后的纯数字串；缺失或非数字为 `""` |
  | `title` | `title` 去掉动作前缀后的标题 |
  | `action` | 标题前缀匹配动词：`读过/想读/在读`、`看过/想看/在看`、`听过/想听/在听`、`玩过/想玩/在玩`、`用过/想用/在用`；无匹配为 `""` |
  | `category` | 由 `<link>` 主机名推断：`music/movie/book/game.douban.com` → `music/movie/book/game`，其余 `""` |
  | `url` | `<link>` 原文 |
  | `cover` | `<description>` 中首个 `<img ... src=...>` 的 URL（单双引号或无引号均支持） |
  | `rating` | `<description>` 中 `推荐:` / `推荐：` 后的短文本（如 `推荐`、`力荐`、`还行`） |
  | `published_at` | `<pubDate>` RFC 2822 → ISO-8601 UTC（`YYYY-MM-DDTHH:mm:ssZ`），支持 `GMT/UTC/Z` 与 `±HHMM` 时区及日期进位；无法解析为 `""` |
  | `comment` | 固定 `""`（RSS 未提供短评字段，保留结构位） |
- **文本安全解码**：`<![CDATA[...]]>` 解包；XML/HTML 实体解码（`&amp; &lt; &gt; &quot; &apos; &nbsp;`、十进制 `&#65;`、十六进制 `&#x4E2D;`），未知实体原样保留；JSON 序列化由 `@json` 正确转义引号、反斜杠与控制字符。
- **容错降级**：缺字段、非法日期、空 XML 均返回空串字段或空 `items`，不抛异常。
- 顶层对象：`title`（频道标题）、`source_url`（调用方传入）、`items`（数组）。

测试：`timeline_test.mbt` 共 10 项，基于脱敏样本 `fixtures/interests.xml` / `fixtures/interests.mbt`（保留真实结构与字段时序，个人标识替换为占位符；10 条条目，覆盖全字段映射、实体/CDATA、日期时区、动作/分类、异常降级、JSON 转义）；`pkg.generated.mbti` 由 `moon info` 生成。

### 2. WASM 导出（`cmd/wasm/main.mbt`、`cmd/wasm/moon.pkg`）

- `pkgtype(kind: "foreign_library")`，`moon.mod` 的 `preferred_target = "wasm-gc"`，链接选项 `use-js-builtin-string: true`。
- 导出函数 `rss_to_timeline(xml, source_url) -> String`；宿主实例化须传：
  ```js
  WebAssembly.instantiate(bytes, {}, {
    builtins: ["js-string"],
    importedStringConstants: "_",
  });
  ```
- 产物：`_build/wasm-gc/release/build/cmd/wasm/wasm.wasm`。
- 已验证标准 `wasm`（MVP）与 `native` 目标也能从同一 core 编译，但本项目的 API 运行时只使用 `wasm-gc`。

### 3. Host（`host/core.mjs`、`host/server.mjs`、`host/index.html`）

Node.js 24、零外部依赖，Fetch API 风格：

- `loadTimelineConverter(wasmPath?)`：一次性实例化 wasm 并校验导出存在。
- `resolveFeedUrl(provided?)`：从入参或 `FEED_URL` 读取配置，要求 HTTPS，不内置任何真实订阅地址。
- `createTimelineHandler(options)`：
  - 上游地址为配置值，**不接受请求参数传入 URL**（防 SSRF）。
  - 300s 内存缓存（`x-cache: HIT/MISS`）与响应 `Cache-Control: public, max-age=300`，避免频繁请求上游。
  - 注入 `source: { title, url, fetched_at }` 与 `X-Fetched-At` 响应头。
  - 响应头含 `Access-Control-Allow-Origin: *`、`Access-Control-Allow-Methods: GET, OPTIONS`、`X-Content-Type-Options: nosniff`；`OPTIONS` 返回 204。
  - 上游异常 / 非 2xx → 502 `{ "error": "upstream_feed_unavailable" }`；非 RSS 或零条目 → 502 `{ "error": "invalid_feed" }`；错误体不泄露内部细节。
- `createHttpServer(handler)` / `host/server.mjs`：提供 `GET /api/timeline`、`GET /`（`host/index.html` 最小 timeline 渲染示例，用 `textContent`/`createElement` 构建 DOM，不使用 `innerHTML`/`eval`）、404 JSON。

测试：`host/host.test.mjs`、`host/security.test.mjs`、`host/config.test.mjs` 共 14 项，覆盖 wasm 导出、HTTP 层、CORS/缓存、502 降级、SSRF 参数篡改、恶意 RSS 内容转义、demo 页 XSS 防护、必填/环境变量/HTTPS 配置校验，以及仓库内无真实个人订阅地址泄露的回归检查。

## API

`GET /api/timeline`（以下 `source_url` / `title` 为占位示意，实际取决于所配置的 feed）：

```json
{
  "title": "示例用户 的收藏",
  "source_url": "https://your-rss-host.example/feed/interests",
  "source": {
    "title": "示例用户 的收藏",
    "url": "https://your-rss-host.example/feed/interests",
    "fetched_at": "2026-12-31T02:30:00.000Z"
  },
  "items": [
    {
      "id": "5027396685",
      "title": "Insufficient Postage",
      "action": "听过",
      "category": "music",
      "url": "https://music.douban.com/subject/34815691/",
      "cover": "https://img3.doubanio.com/view/subject/s/public/s33472727.jpg",
      "rating": "推荐",
      "published_at": "2026-12-31T02:10:04Z",
      "comment": ""
    }
  ]
}
```

博客页面跨域调用：

```js
const data = await fetch("http://127.0.0.1:8787/api/timeline").then((r) => r.json());
```

## 构建、测试与运行

```sh
npm test          # moon build --target wasm-gc --release && moon test && node --test host/*.test.mjs
npm run build     # 仅编译 wasm
FEED_URL=https://your-rss-host.example/feed/interests npm start
```

`npm test` 结果：MoonBit 10/10、Host + 安全 + 配置 14/14；`moon check --target wasm-gc --deny-warn` 无警告。实机验证：配置真实订阅源后返回 200、10 条条目，二次请求 `x-cache: HIT`。

## 部署与集成约束

- `_build/` 与 `*.wasm` 被 `.gitignore` 忽略，部署流水线必须先执行 `npm run build` 再启动服务或测试。
- 真实 `FEED_URL` 应仅存在于部署环境的密钥/环境变量中，不要写入仓库、README 或提交历史；`.env` 建议加入本地 gitignore。
- `wasm-gc` 的 JS string builtins 需要宿主支持 `builtins: ["js-string"]`（Node 24、现代 Chrome 已验证；Cloudflare Workers 部署前需先确认 workerd 支持该选项，否则改用 `wasm` 目标并配线性内存字符串 glue）。
- **PHP 调用**：当前 `wasm-gc` 产物导入 JS 专用 `_` string builtins 全局常量，无法在 PHP 的 Wasmtime/Wasmer/WAMR 等运行时中实例化。推荐 PHP 通过 HTTP 调用本 API（复用缓存与 CORS）；若要求 PHP 进程内加载 wasm，需新增 `--target wasm` 的 C-ABI 字节级 shim 与 PHP 扩展绑定并单独按 FDD 验证。
