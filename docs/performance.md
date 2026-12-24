# V2bX 并发性能验证

## 2026-12-24 协议兼容性复测

本轮只修改服务端。独立 Hy2 由 V2bX 的 `third_party/hysteria-core` 提供。TUIC 使用 `third_party/sing-quic`，AnyTLS 使用同级 `sing-anytls`。使用 `build-performance-local.sh` 构建的 Linux amd64、arm64 文件已核对模块来源及 SHA-256。正式版 v1.4.12 的 `go.mod` 已固定这次发布的两个服务端依赖，自动构建不依赖本地工作区。

| 协议 | 服务端改动 | 回归结果 |
| --- | --- | --- |
| AnyTLS | 单流 FIN 取消待完成的拨号，丢弃迟到的确认。控制帧等锁 5 秒仅记录告警。地址完整时直接解析首帧，跨帧保留原读取路径 | 官方 v0.0.4（v1）、v0.0.13（v2）、旧 sing-box 和 Mihomo 1.19.32 各测整形开关与 9 个场景，新旧服务端均通过 72 项。项目客户端另通过 18 项 |
| TUIC v5 | 第一片确定回包模式，第一份完整数据报启动路由。每条 QUIC 连接按需使用一个清理定时器，清理未收齐的分片与未完成首次路由的关联 | Mihomo 1.19.32、sing-quic v0.6.5、项目客户端均通过 native 和 quic 模式。另用本机 QUIC 顺序及逆序发送两片，5 轮共 20 次，路由入口和收到的 2048 B 数据报目标均一致 |
| 独立 Hy2 | 每个 UDP 会话按目标及包号同时保留最多 8 组、128 KiB 分片，5 秒过期，完成后释放载荷，短期去重最多 250 毫秒。TCP 嗅探首段按实际转发量计一次 | A0、B0、A1、B1 交错样本从 0 恢复到 4096 B，重复片未重复转发。开启嗅探后首段上行计数从 0 恢复到 69 B。官方 v2.13.0 客户端 TCP 69+9 B、UDP 3000 B，双向各计 3078 B |

本机项目客户端从未改动的 `sing-box` 工作区 `5bd9b7807` 临时编译，使用 anytls/sing-anytls v0.0.11 和 sing-quic `7e0a5869a5f4`。AnyTLS 场景覆盖握手、复用、下载、服务端先发、并发、取消、UoT、断线重连和服务端重启。TUIC 两种模式及独立 Hy2 各验证 4 次 TCP 回显、3 条 UDP 关联，每条发送 2048、40、4096、64 B。未改客户端仓库及安装包。

测试中 Mihomo 启动后立即发起请求曾超时或重置，新旧对照统一等待 200 毫秒。独立 Hy2 临时服务首次连接曾被拒绝，增加就绪检测后测到一次冷启动约 3 秒，等实际监听后单独连跑 3 轮和完整复测均通过。未修改生产启动参数。

5,000 人名单下，AnyTLS 500 并发、TUIC 300 并发 18,000 次 UDP 回显、独立 Hy2 300 并发 3 轮下载通过。相关服务端包通过竞态检测。保留既有协议格式、填充与整形、心跳、拥塞控制和发送分片策略。沿用 TUIC 单向流错误处理与独立 Hy2 的 TCP 关闭行为。这些数据来自 macOS 本机回环，未进行公网或手机整机测试。

实现参考 [AnyTLS 的握手和关闭语义](https://github.com/anytls/anytls-go/blob/fd6167acd6d73b9fa3e607659951847fbc9e6c50/docs/protocol.md#L60-L77)、[meow-rs 流取消](https://github.com/meow-rs/meow-rs/blob/e27b93c2a6bb0c7e34475b8976d3c7e054fed6ef/crates/meow-listener/src/anytls.rs#L422-L459)、[TUIC 的关联和回包模式](https://github.com/tuic-protocol/tuic/blob/8e118f242f24a17a9f487dc344cc50d7e63e557e/SPEC.md#L170-L189)、[Mihomo 重组后派发](https://github.com/MetaCubeX/mihomo/blob/v1.19.35/transport/tuic/v5/server.go#L89-L123)、[Wind 的连接级清理](https://github.com/rust-proxy/wind/blob/bb37526f591201cd0ff073a35f6317ffdb5314fa/crates/wind-tuic/src/server/association.rs#L90-L111)、[Hy2 分片规则](https://github.com/HyNetworks/hysteria-website/blob/7cf20694720abc95ae2b869255969ec1097c2f2d/docs/docs/developers/Protocol.md#L111-L117)和 [sing 缓存转发计量](https://github.com/SagerNet/sing/blob/36ef201ba83372f2b3da4c424476d817f0c6074b/common/bufio/copy.go#L33-L57)。

## 2026-12-24 用户热更新、会话回收与上报

这轮调整只在服务端生效。完整构建使用同级 V2bX、sing-box_mod、sing-anytls 工作区和 V2bX 自带的 sing-quic、hysteria-core。运行 `build-performance-local.sh` 前请确认三个工作区均包含本轮修改。单独使用 V2bX 已固定的旧版依赖可以编译，但缺少新版入站的整批更新和部分会话回收逻辑。Hy2 只使用独立核心。

### 本机结果

Apple M4、macOS arm64、Go 1.27.3、GOMAXPROCS=2。下表为 5 轮中位数，每轮 80 次。[逐轮数据](server-update-benchmarks.csv)。

| 测量范围 | 每次耗时 | 每次堆分配 | 分配次数 |
| --- | ---: | ---: | ---: |
| 5,000 人 JSON 名单，原解析器 | 3.801 ms | 1,240,625 B | 10,101 |
| 5,000 人 JSON 名单，完整解码并按上轮人数预留空间 | 1.901 ms | 508,846 B | 5,063 |
| AnyTLS 入站 5,000 人替换 1 人 | 1.267 ms | 622,968 B | 21 |
| AnyTLS 入站 50,000 人替换 1 人 | 11.244 ms | 5,278,264 B | 133 |
| TUIC 入站 5,000 人替换 1 人 | 932 ns | 66 B | 1 |

名单测试用相同模拟 HTTP 响应交替运行，基线为 V2bX `e58e815` 的名单解析器。入站基准只测凭据表，测试时没有活动连接，不含面板拉取、名单比较、关闭连接和网络传输。修改前 5,000 人替换 1 人需要两次重建，AnyTLS 约 1.48 MB、10,038 次分配，TUIC 约 1.20 MB、77 次分配。

独立 Hy2 在 512 条活跃 UDP 会话上分别重组 4 个 1,024 B 分片，再收普通包。重组器对已完成载荷的残留引用由合计 3.5 MiB 降为 0。保留最后完成的包标识以抑制重复分片。这与下文的首包释放分别测试，两个结果都不代表进程 RSS。

### 兼容与故障检查

- 本轮保留 AnyTLS 的填充方案、整形规则、分片格式、心跳间隔、QUIC 拥塞控制和发包参数。用户配置的 TCP 业务限速可在已有连接上更新。没有给 UDP 增加新的等待或整形。服务端身份管理参考 [AnyTLS 服务端](https://github.com/anytls/sing-anytls/blob/v0.0.13/service.go#L63-L124) 与 [TUIC 服务端](https://github.com/SagerNet/sing-quic/blob/4e091c6056158a16dc623e6be8366ccdeb91a962/tuic/service.go)。独立 Hy2 参考 [TCP 复制](https://github.com/HyNetworks/hysteria/blob/9e099131c474a699d2c310bab676d0d717c497f0/core/server/copy.go#L19-L60)、[监听清理](https://github.com/HyNetworks/hysteria/blob/9e099131c474a699d2c310bab676d0d717c497f0/core/server/server.go#L116-L122) 和 [分片释放](https://github.com/SagerNet/sing-quic/blob/4e091c6056158a16dc623e6be8366ccdeb91a962/hysteria2/packet.go#L387-L410)。
- AnyTLS 三类现有客户端与整形开关组合共 54 项通过。TUIC 在 cubic、new_reno、bbr 下验证凭据轮换、其他用户不断线、native 与 quic 两种 UDP 模式的 512 B 及 4,096 B 回显。独立 Hy2 用官方 v2.13.0 客户端验证 TCP 5 B 和分片 UDP 3,000 B，双向各计 3,005 B。
- GOMAXPROCS=3，5,000 人名单下的 AnyTLS 500 并发、TUIC 300 并发 18,000 次 UDP 回显、独立 Hy2 300 并发 3 轮下载均通过计量核对。未测公网长期吞吐和 RSS。
- 模拟面板覆盖新增失败重试、合法空表、截断响应、设备数和速率单独变化、同一出口多个账号、轮询间隔调整、503、未确认响应及配置文件重载。用户 ETag 在应用完成后确认。在线数优先使用有效的独立列表，空表时兼容本项目名单内的 `alive_ip`，接口持续异常时按本地面板的 120 秒缓存寿命处理。
- 上报使用同一 `X-Report-ID` 和同一份请求内容重试，新流量另行聚合。本地配套面板 `UniProxyController::reportOnce` 的去重缓存为 24 小时。旧面板忽略该头或缓存已经过期时，响应丢失后的重试仍可能重复记账。待报数据保存在进程内，同一面板节点的配置重载会接续。进程正常退出会尝试最后上报，强制结束或退出时面板持续不可用仍可能丢失待报数据。
- 12 个相关 Go 包通过竞态检查，另通过定向 `go vet` 和 53 项脚本测试。测试跳过了需要实际面板、写证书和无限等待的旧用例。两个 Linux 架构完成交叉编译和 SHA-256 校验，未推送或部署。

## 2026-12-24 服务端封包和缓冲区复测

本轮使用本地 V2bX、sing-box_mod、sing-anytls 和 V2bX 内的两个 third_party 模块。Apple M4、Go 1.27.3、GOMAXPROCS=2，每项取 5 轮中位数。[查看逐轮结果](server-packet-benchmarks.csv)。测试统计每次操作的临时堆分配，未计入实际 QUIC 传输和网卡收发。0 B 表示该基准在缓冲池预热后的测量结果。

| 操作 | 分配字节，优化前 → 后 | 分配次数，优化前 → 后 |
| --- | ---: | ---: |
| AnyTLS 整形，2 次控制写入和 4 次 1 KiB 写入 | 7,210 → 336 | 27 → 21 |
| AnyTLS 整形，2 次控制写入和 4 次 32 KiB 写入 | 5,774 → 528 | 39 → 33 |
| TUIC IPv4 下行，1 KiB 单包 | 154 → 0 | 8 → 0 |
| TUIC IPv4 下行，4 KiB 分片 | 1,002 → 0 | 37 → 0 |
| 独立 Hy2，未分片发送成功，含序列化 | 8 → 0 | 1 → 0 |

AnyTLS 和独立 Hy2 各跑 10 万次每轮，用临时模块和 Go overlay 对比修改前的对应函数。TUIC 各跑 15 万次每轮，参考路径沿用旧编码器。TUIC 接收侧为协调入队和关闭增加了互斥锁，未分片消息的单次入队和取出从 29.4 ns 增至 33.0 ns，两组均无堆分配。独立 Hy2 的 128 条模拟 UDP 会话保持活跃时，强制 GC 后仍由回调持有的 1,152 字节首包从 128 个降到 0 个。

### 上游依据与兼容性

- AnyTLS 对照 [协议文档](https://github.com/anytls/anytls-go/blob/v0.0.13/docs/protocol.md) 和 [sing-anytls 的 WASTE 写入](https://github.com/anytls/sing-anytls/blob/v0.0.13/session/session.go#L479-L499)。复用缓冲区后仍将填充区全部清零。sing-box、Mihomo、anytls-go 的整形开关组合共通过 54 项回环测试。
- TUIC 依据 [v5 Packet](https://github.com/tuic-protocol/tuic/blob/master/SPEC.md#packet)，保留 [sing-quic 的分片步长](https://github.com/SagerNet/sing-quic/blob/4e091c6056158a16dc623e6be8366ccdeb91a962/tuic/packet.go#L69-L117)，借鉴 [Mihomo 对分片复用缓冲区的处理](https://github.com/MetaCubeX/mihomo/blob/v1.19.35/transport/tuic/v5/frag.go#L19-L91)。与旧编码器逐字节核对。用上一版 TUIC 客户端分别测试 cubic、new_reno、bbr 的 native 和 stream 模式，每组 8 个回包，上传 128 B、下载 14,698 B，计量一致。
- 独立 Hy2 沿用 [Hysteria 2 的分片规则](https://v2.hysteria.network/docs/developers/Protocol/#fragmentation) 和 [v2.14.1 的发送流程](https://github.com/HyNetworks/hysteria/blob/9e099131c474a699d2c310bab676d0d717c497f0/core/server/udp.go#L249-L269)。参照 [sing-quic 按包头和载荷计算空间](https://github.com/SagerNet/sing-quic/blob/7e0a5869a5f4/hysteria2/packet.go#L71-L86)。服务端只在收到回复后分配序列化空间。24 字节包头下的 4,072、4,073、4,096 字节回复均由 v2.6.4 和 v2.13.0 客户端完整接收，每组 9 个回包，上传 144 B、下载 18,770 B。超过 4,096 字节的下行数据报丢弃，防止转发截断内容。旧客户端主动发送的载荷限制保持原样。

本机 5,000 用户名单下的 AnyTLS 500 并发、TUIC 300 并发 18,000 次回显和独立 Hy2 300 并发 3 轮下载均通过计量核对。生产线路的延迟、吞吐与常驻内存仍需单独测量。

## 2026-12-23 v1.4.10 与 v1.4.11 对照

2026-12-23 在 Apple M4、macOS arm64、Go 1.27.3 上运行。基线取 V2bX v1.4.10 的 `e2189b60` 和它锁定的 sing-box_mod `623862366`。把同一套负载测试复制到基线源码副本。优化版使用两个本地仓库的工作区代码，两组都关闭 go.work，保留 V2bX 仓库内的 sing-quic 和 hysteria-core。逐轮数据中的 `v1.4.10-perf-local` 是发版前的本地测试标识。v1.4.11 正式构建固定使用 sing-box_mod 提交 [23b60172a](https://github.com/xshhhlol/sing-box_mod/commit/23b60172ac28f9fe2eecdcca36838c84aca624ba)。构建方法和测试命令见 [README](../README.md#本地性能版构建)。

## 单项内存开销

表中的分配量指每次操作产生的临时堆分配。0 B 仅适用于这里测量的路径。加载用户、解析面板响应、建立新连接和加密传输仍需要内存。

| 测试项目 | 原版 | 本地优化版 |
| --- | ---: | ---: |
| 5,000 人列表顺序不变，1 人修改速度 | 948,506 B，20,048 次 | 96 B，2 次 |
| 5,000 人列表无变化 | 约 948,410 B | 0 B |
| 5,000 人完全倒序 | 约 948,410 B | 328,000 B |
| 500 人重复连接，同一 IP，已生成用户标识，无限速 | 319 B | 0 B |
| 同上，节点限速 100 Mbps | 431 B | 0 B |
| 同目标 1,200 B 普通 UDP，域名规则下的审计和计数 | 1,824 B | 0 B |
| 同上，开启协议规则 | 1,920 B | 0 B |
| 独立 Hy2，500 人轮流调用流量计数 | 112 B | 0 B |

独立 Hy2 批量增加再删除 5,000 个账户，单轮从 4.09 ms 降到 0.51 ms。原先为每个账户分别启动 goroutine，再竞争同一把写锁。优化后按批处理，认证读取仍受锁保护。

`TestAuditIdleHeap` 模拟 1,000 个带首包缓存、处于等待读取状态的 UDP 转发循环。每次在启动前和全部进入等待后各执行两轮 GC，三次测试的堆增量中位数从 17.66 MiB 降到 2.09 MiB。这个测量只包含模拟转发循环，进程 RSS 还包括 QUIC、连接状态、运行时等开销。底层不支持等待读取的连接继续使用原读取方式。

## 协议负载

- AnyTLS 使用 500 个独立用户、22 条本地路由正则，每条连接先收发 HTTP 首包，随后删除并重新添加另外 100 个账户，再各做 32 次 256 B 和 32 次 32 KiB 回显。大包单方向合计 500 MiB。
- TUIC 使用 300 个独立用户和 16 个 UDP 回显目标。启用嗅探、域名、IP、协议规则和访问记录。每轮除首包外测量 18,000 次 1,024 B 回显。
- 独立 Hy2 使用 300 个独立 QUIC 客户端，在已建立的 TCP 流上每轮各下载 256 KiB。吞吐计时排除建连。
- 回显吞吐按单方向有效载荷计算。客户端、代理和回显服务在同一台机器上，端到端累计分配包括三方。小包延迟为并发回显耗时。

### 最终构建对应源码的回环对照

设置 Go 并行度后，在同一台机器上用两个独立测试程序交替运行。每个版本取 4 次成功运行的中位数，P95 一列取每轮 95 分位延迟的中位数。表内顺序均为原版 → 优化版。[逐轮数据](performance-results.csv)包含未完成的建连尝试。

| 协议 | GOMAXPROCS | 吞吐 | 小包 P95 | 传输期间累计分配 |
| --- | ---: | ---: | ---: | ---: |
| AnyTLS | 2 | 300.60 → 329.15 MiB/s | 26.07 → 17.65 ms | 100.17 → 100.09 MiB |
| AnyTLS | 4 | 491.80 → 482.15 MiB/s | 12.80 → 11.88 ms | 100.98 → 101.04 MiB |
| TUIC | 2 | 14.75 → 17.80 MiB/s | 36.72 → 30.07 ms | 474.38 → 165.40 MiB |
| TUIC | 4 | 20.95 → 26.75 MiB/s | 25.97 → 20.04 ms | 470.66 → 162.46 MiB |
| 独立 Hy2 | 2 | 150.67 → 151.24 MB/s | 未测 | 44.90 → 45.11 MB/轮 |
| 独立 Hy2 | 4 | 131.94 → 148.13 MB/s | 未测 | 45.63 → 45.46 MB/轮 |

TUIC 测试的普通载荷中有连续零字节，按 DNS 解释时，头部声明的问题数远超包长能容纳的数量。原先嗅探器仍会分配和增长问题列表。现在先检查长度下界，保留末尾问题字段截断的兼容行为，再交给原解析器。两组负载的累计分配都下降约 65%，这个比例会随报文内容和审计规则变化。单独用 pprof 对比加上长度判断前后的中间版本，DNS 解包的采样分配约从 276 MiB 降到 4.6 MiB。

AnyTLS 的四线程组吞吐中位数低约 2%，两线程组高约 9.5%。四线程组原版每次在 456 到 508 MiB/s 之间，优化版在 480 到 500 MiB/s 之间。早先一次四线程试跑还出现过明显的系统负载波动。现有结果不足以承诺每台机器上的吞吐完全没有变化。

Hy2 在优化版测试中出现两次建连超时，一次在中间版本的四线程测试，一次在最终版的两线程测试。超时发生在客户端建立连接期间，均未进入吞吐计时。保留失败记录并补跑后，两组均取得完整样本。另用同一认证器和 5,000 人名单，在原版和优化版各做 10 批、每批 300 个连接的独立认证与开流测试，两边均完成 3,000 次。暂未定位超时原因。

## 功能检查与边界

保留原超时、传输窗口、并发设置、限速、设备数限制、路由、审计和上报阈值。回归包含用户增删、在线设备轮换、限速更新、流量上报期间的并发写入、UDP 首包和多目标、规则热更新以及 Xray H2/H3。另做了竞态检查，H2/H3 实际回环只跑常规测试。Xray 的 500 路并发用例验证连接表和流量计数，没有测量 Xray 满载吞吐。

常规回归跳过了依赖外部服务或本地面板、写证书、持续等待配置变化的旧用例。首次运行旧证书用例时测试凭据被 Cloudflare 拒绝，未签发证书。

两个 Linux 架构的可执行文件经过交叉编译、构建依赖核对和 SHA-256 校验。尚未在 Linux 生产线路上验证长时间 RSS、CPU、丢包率、建连成功率和公网吞吐。安装脚本仍从原发布渠道取包。
