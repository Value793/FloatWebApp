# FloatWeb server renderer

独立 Node + Playwright Chromium + ffmpeg 服务：用户 URL 在服务端浏览器执行，服务端循环截图后编码成 H.264 / MPEG-TS HLS。iOS 只需将返回的 `playlistUrl` 交给 AVPlayer；iOS 退到后台、没有客户端 JavaScript、甚至暂时没有播放器连接时，采帧仍持续运行到 TTL 或 DELETE。网页自身脚本在服务端 Chromium 中执行。

默认 8fps，可配置 5–10fps；HLS 片段 2 秒，滑动窗口 6 段，通常有数秒播放延迟。不是 60fps，也不是低延迟交互远程桌面。输出无音轨；网页原有音视频声音、登录交互、鼠标键盘控制、DRM 和 WebSocket 依赖网页不在此版功能中。页面普通动画、HTTP 请求和定时器正常运行；WebSocket 关闭以避免任意隧道。

## Docker 部署

要求 Linux Docker Engine + Compose、到镜像仓库/软件仓库和待渲染公网的网络连接。镜像固定 Playwright 1.56.1（自带对应 Chromium），构建时安装 ffmpeg/libx264、tini 和 Node 依赖。无需宿主安装 Chromium 或 ffmpeg。

```sh
cd /root/workspace/FloatWebApp/server
cp .env.example .env
openssl rand -hex 32
# 将生成值填入 .env 的 API_TOKEN，将 PUBLIC_BASE_URL 改为实际 HTTPS origin。
docker compose up --build -d
docker compose logs -f
```

Compose 仅把 8080 绑定到宿主 127.0.0.1，需在该端口前部署 HTTPS 反向代理；iOS 生产使用有效 HTTPS 证书。`PUBLIC_BASE_URL` 必须为客户端可访问的 origin，例如 `https://render.example.com`，无路径/查询参数；服务不信任 Host / X-Forwarded-* 生成播放地址。反向代理关闭 HLS 缓存，创建请求上游超时建议 90 秒，保留 Authorization；不要记录 `/streams/` 的完整路径，它本身是凭据。

nginx 示例：

```nginx
location / {
    proxy_pass http://127.0.0.1:8080;
    proxy_set_header Authorization $http_authorization;
    proxy_read_timeout 90s;
    proxy_buffering off;
    proxy_no_cache 1;
    access_log off;
}
```

默认每个浏览器独立进程；CPU/内存随网页复杂度与分辨率变化。Compose 给出 2 CPU / 3GiB 内存、512MiB shm、256MiB HLS tmpfs 与 4 会话上限，建议部署初期把 `MAX_SESSIONS=1`，实际测量后增加。输出文件存于 tmpfs，进程启动会删除自身目录下匹配随机会话命名的残留目录。单进程独占输出目录，不支持多个副本共享目录；多副本需会话粘性路由。

容器以 pwuser 非 root 运行、只读根文件系统、丢弃 capabilities、禁止提升权限，并有进程/资源限制。Playwright 默认 Chromium 无浏览器内核沙箱，因此对不可信网页的隔离边界是容器；公网多租户生产建议部署在专用节点并使用 gVisor/Kata 等额外隔离，避免与凭据或内部服务共置。保持默认公网目的地策略并在基础设施层限制出站到受保护网段，不使用 host networking 或挂载 Docker socket。

## 接口精确格式

### 创建

```http
POST /sessions
Authorization: Bearer <API_TOKEN>
Content-Type: application/json

{"url":"https://example.com/","width":1280,"height":720}
```

`url` 必填，http/https，禁止 URL 用户名/密码；`width` / `height` 可省略，默认 1280×720。两者必须是 240..1920 的偶数整数，面积最大 2073600 像素。请求体最大 16KiB。创建等待首个 HLS 清单可读后返回，通常至少数秒，建议客户端超时 90 秒。

HTTP 201：

```json
{
  "id": "<64 lowercase hexadecimal characters>",
  "token": "<different 64 lowercase hexadecimal characters>",
  "playlistUrl": "https://render.example.com/streams/<id>/index.m3u8",
  "expiresAt": "2026-11-28T00:00:00.000Z"
}
```

`expiresAt` 是 UTC ISO 8601 固定到期时间，从会话开始创建计时，播放不会续期。示例时间仅示意格式。

### 播放

```http
GET /streams/<id>/index.m3u8
GET /streams/<id>/segment-000000000.ts
```

也支持 HEAD。`id` 使用 cryptographic random 32 bytes，因此整个路径是不可猜测的 bearer capability，HLS 不要求 Authorization header 或查询参数；清单中的相对片段 URL 自动沿用同一路径，兼容 AVPlayer。持有 URL 即可观看，不要公开分享或写入分析日志。HLS 和 TS 均返回 `Cache-Control: no-store`；TTL 过期、DELETE 或服务重启后返回 404。不存在 GET 会话状态/续期接口。

### 删除

```http
DELETE /sessions/<id>
Authorization: Bearer <token returned by POST, or API_TOKEN>
```

返回 HTTP 204。关闭 Chromium、终止 ffmpeg、删除全部会话文件。使用 API_TOKEN 重复删除仍为 204；会话删除后其控制 token 不再可用，返回 401。调用方在播放器停止/更换 URL 时尽量主动 DELETE，TTL 作为兜底。

### 健康与错误

`GET /healthz` → `200 {"ok":true}`，表示 HTTP 服务存活（不预跑 Chromium/ffmpeg）。错误统一 `{"error":"message"}`；400 输入或目的地受阻、401 鉴权失败、404 无匹配会话/资源、410 启动中会话过期、413 过大、415 非 JSON、429 限流、503 容量满/停机、500 初始化失败。创建配额满时返回 503；先删除旧会话或等待 TTL。

```sh
curl -X POST https://render.example.com/sessions \
  -H "Authorization: Bearer $API_TOKEN" \
  -H 'Content-Type: application/json' \
  -d '{"url":"https://example.com","width":1280,"height":720}'

curl -X DELETE "https://render.example.com/sessions/$SESSION_ID" \
  -H "Authorization: Bearer $SESSION_TOKEN"
```

## 配置

| 环境变量 | 默认 | 说明 |
|---|---|---|
| API_TOKEN | 必填 | 至少 32 字符，建议 32 随机 bytes 的 hex；示例占位值会报错退出 |
| PUBLIC_BASE_URL | http://localhost:8080 | 客户端可访问 origin，生产设置 HTTPS |
| PORT | 8080 | 容器监听端口 |
| FPS | 8 | 整数 5..10 |
| MAX_SESSIONS | 4 | 整数 1..32，包含启动中/清理中的会话 |
| SESSION_TTL_SECONDS | 900 | 整数 30..86400；固定 TTL，每至多 5 秒清理，访问到期立即 404 |
| RATE_LIMIT_PER_MINUTE | 120 | 每个 TCP 来源 IP 每分钟总请求数，包含 HLS |
| CREATE_LIMIT_PER_MINUTE | 6 | 每个来源 IP 每分钟的鉴权后创建请求 |
| ALLOW_PRIVATE_NETWORKS | false | 仅字面 `true` 开放私网测试；会同时开放元数据/loopback，不用于公网部署 |

限流是单进程、固定一分钟窗口、最多 10000 个 IP key，不信任代理转发 IP。反向代理后的客户端会共享代理 IP 配额，可调整默认值；正式公网入口另加真实 IP 限流。API_TOKEN 是服务级共享凭据，应用如需用户隔离，应在自己的认证后端调用此服务。

## 出站校验

初始 URL 校验与实际网络 socket 都校验。Chromium 显式走本地 HTTP/CONNECT 代理，禁止 loopback 自动绕过、禁用 QUIC、限制非代理 WebRTC UDP，阻止 service worker 与 WebSocket；非 http(s) 网络路由中止。代理拒绝 localhost/.local、loopback、私网、链路本地（包含云元数据）、CGNAT、组播和保留地址，检查 DNS 全部 A/AAAA 答案。任一答案非公网则整次连接拒绝。每次新连接重新查询并在校验后直接连接字面 IP，避免校验与连接间再次 DNS 解析；重定向、iframe 和网页子资源同样通过代理。

IPv6 仅允许 2000::/3 范围并排除特殊/文档/过渡地址，IPv4-mapped IPv6 按 IPv4 再检查。DNS/连接失败终止请求，不回退到直连。测试私网页面时仅在隔离环境显式 `ALLOW_PRIVATE_NETWORKS=true`。

## 测试与实际验证状态

常规测试无需 Chromium/ffmpeg，但需 Node >=22 和 npm 依赖：

```sh
npm install --ignore-scripts
npm test
```

覆盖 URL 规范化（数字/十六进制 loopback）、私网和 IPv6、混合 DNS 答案、重绑定再次解析、HTTP/CONNECT 代理拦截、宽高限制、容量预留、创建失败回收、创建中关闭、TTL、鉴权/播放路径/删除、限流内存上限。

真实动态 HLS 检查需 ffmpeg 与 Playwright 对应 Chromium：

```sh
npx playwright install --with-deps chromium
npm run test:integration
```

动态测试启动本地变化页面（显式测试私网策略）、实际 Chromium 和 ffmpeg；首次清单生成后 6.5 秒没有任何播放客户端请求，再检查清单推进与最新 TS 的 SHA-256 改变，最后验证 DELETE 等价清理所有文件。此测试默认 skip，可通过上述命令开启。

也可在完整镜像里跑（镜像使用已安装依赖，把测试目录只读挂入）：

```sh
docker compose build
docker compose run --rm -v "$PWD/test:/app/test:ro" renderer npm test
docker compose run --rm -v "$PWD/test:/app/test:ro" renderer npm run test:integration
```

主执行环境已在 Ubuntu 24.04 / arm64 上安装并运行 Node、Playwright 1.56.1 对应 Chromium 与 ffmpeg：常规测试 10 项通过，动态集成测试 1 项通过。动态测试确认没有播放客户端请求时，HLS 清单持续推进，TS 哈希与解码后 RGB 像素哈希均变化，删除后会话文件清空。Docker 镜像构建、iOS AVPlayer/PiP 与真实服务器部署尚未执行；这些结果仍需对应环境验收。
