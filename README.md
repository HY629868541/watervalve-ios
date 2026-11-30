# 蓝牙水库 · iOS 云端编译工程（GitHub Actions → 未签名 IPA → 全能签）

> 目标：**只用 Android 手机**，在 GitHub 网页上点一下 Run workflow，等 macOS Runner 把 App 编出来，
> 下载 `WaterValve-unsigned.ipa`，用**全能签**在 iPhone 上签名安装。不需要 Mac，不需要付费开发者账号。

---

## 1. 这套东西是什么

| 路径 | 作用 |
|---|---|
| `Sources/*.swift` | App 源码（蓝牙水表：扫描/连接/0x23/0x85/下单/上传/清账/实时日志） |
| `Resources/Info.plist` | 蓝牙与网络权限、启动屏、设备能力声明 |
| `project.yml` | **XcodeGen** 配置：一条命令生成 `.xcodeproj`（仓库里不存 xcodeproj，避免冲突） |
| `scripts/typecheck.sh` | `swiftc -typecheck`，最快的语法/类型检查 |
| `scripts/build-unsigned.sh` | `xcodebuild build`，`CODE_SIGNING_ALLOWED=NO` |
| `scripts/package-ipa.sh` | 把 `.app` 打成 `Payload/xxx.app` → `dist/xxx-unsigned.ipa` |
| `scripts/import-signing.sh` | 可选：从 Secrets 导入 P12 / 描述文件 |
| `scripts/build-signed.sh` | 可选：有证书时直接出已签名 IPA |
| `.github/workflows/build-ios.yml` | 云端流程：生成工程 → 类型检查 → 编译 → 打包 → 上传 Artifact |

工程没有 `.xcodeproj` 是**故意的**：xcodeproj 里塞满绝对路径和 UUID，多人/多机改动必冲突。
CI 里用 XcodeGen 现场生成；本机装了 XcodeGen 也能 `xcodegen generate` 一键得到。

---

## 2. 云端构建做了什么

```
checkout → 解压（如果仓库里只放了 zip）→ 打印 Xcode/SDK 版本
→ brew install xcodegen → xcodegen generate → xcodebuild -list
→ swiftc -typecheck（先过一遍语法/类型）
→ xcodebuild -configuration Release -sdk iphoneos CODE_SIGNING_ALLOWED=NO
→ ditto 打包成 dist/WaterValve-unsigned.ipa
→ upload-artifact（IPA + 构建日志）
```

- Runner：`macos-14`（Apple Silicon，预装 Xcode 15.4 左右）
- Deployment Target：**iOS 15.0**（SwiftUI + async/await 的最低舒适线）
- Bundle ID 默认 `com.eta.watervalve`，可在 Run workflow 时改，也可以在 `project.yml` 里改死
- 不引入任何第三方依赖（CoreBluetooth / CommonCrypto 都是系统自带）
- 构建失败时 `build-logs` 这个 Artifact 照样会传（`if: always()`），方便看编译错误

---

## 3. 签名方案：为什么走「未签名 IPA + 全能签」

### 3.1 全能签的实际能力（查过的资料）

| 问题 | 结论 | 依据 |
|---|---|---|
| 支持导入未签名 IPA 吗 | **支持**，它就是干这个的：导入 IPA → 签名 → 安装 | 官网与帮助页的功能分类：安装 / 证书兑换与导入 / **签名与多开** / 资源下载导入 / 动态库注入 |
| 支持 P12 + mobileprovision 吗 | **支持**，帮助页里有「证书兑换与导入」 | 同上；站点还直接卖「P12 证书兑换码」 |
| 有在线签名服务吗 | 有：官方渠道提供 P12 证书兑换码，App 内导入后本地签 | <https://sign.drnrt8.cn/> 页脚购买入口 <https://sign.nuosike.com/pay> |
| 支持个人 / 企业证书吗 | 支持导入自己的证书；签名本身免费，可离线 | 官网：「签名功能完全免费，可脱离联网」 |
| 对 Bundle ID / UDID / 证书类型的要求 | **不是全能签的限制，而是苹果的限制**：开发者证书（个人/企业/Ad Hoc）签出来的 App 只能装在描述文件覆盖的 UDID 上；Bundle ID 必须与描述文件里的 App ID 匹配，或使用通配 App ID | 苹果签名机制本身 |

来源：全能签官网 <https://sign.nuosike.com/>、下载/帮助页 <https://sign.drnrt8.cn/>（无锡诺思客信息技术有限公司，版本 27.x，iOS 12+）。以上为公开页面信息，签名行为以你手上的版本为准。

### 3.2 结论：选方案 A

```
GitHub macOS Runner ──→ 未签名 IPA（Artifact 下载）
                              │
        Android 手机浏览器下载 ─┘
                              │
              全能签（iPhone 上）导入 IPA + 证书 → 签名 → 安装
```

方案 B（云端直接签）**没有付费账号时不可行**：
`xcodebuild -exportArchive` 需要一份能签这个 App ID 的证书＋描述文件；免费 Apple ID 的「个人团队」证书只能在
Xcode/AltStore 这类工具里对**你本人 Mac 连着的设备**签发，没法在 CI 里自动化，而且 7 天过期。
所以云端只负责「编译」，签名交给全能签 + 你手上的证书。

### 3.3 你必须自备的东西（这是硬门槛，不能绕）

- **一张能用的签名证书**：P12 + 描述文件（个人开发者 / 企业 / Ad Hoc，或全能签兑换来的证书）。
- 描述文件里**包含目标 iPhone 的 UDID**（企业证书除外）。
- Bundle ID 对得上：要么把 workflow 的 `bundle_id` 填成描述文件里的 App ID，要么描述文件用通配 `com.xxx.*`。

> 未签名 IPA **不能直接装**。没有证书就没有合法签名，任何说「未签名也能装」的都是骗人的。
> 本项目也不会去伪造签名或借用来路不明的企业证书。

### 3.4 可选：云端直接签（有证书时）

仓库 **Settings → Variables** 设 `SIGN_ENABLED=true`，**Secrets** 里放：

| 名称 | 内容 |
|---|---|
| `P12_BASE64` | `base64 -i cert.p12 \| pbcopy` 的结果 |
| `P12_PASSWORD` | P12 密码 |
| `PROVISION_BASE64` | 描述文件的 base64 |
| `TEAM_ID` | 10 位 Team ID（`security cms -D -i x.mobileprovision` 里的 `TeamIdentifier`） |

变量 `EXPORT_METHOD` 可选 `development` / `ad-hoc` / `enterprise`。
没设 `SIGN_ENABLED` 时这两步会跳过，只出未签名 IPA。

**安全**：私钥、密码、Apple ID 一律不进仓库；只用 GitHub Secrets；不用来源不明的企业证书。

---

## 4. 快速开始（详细手机版见 `docs/安卓手机操作教程.md`）

```bash
# 有电脑/会 git 的话
git init && git add . && git commit -m "init"
git remote add origin https://github.com/<你>/<仓库>.git
git push -u origin main
```

然后 GitHub 网页 → **Actions → Build iOS IPA → Run workflow**，等 5~10 分钟 →
本次运行页面底部 **Artifacts → WaterValve-ipa** 下载 → 解压得到 `.ipa` → 交给全能签。

---

## 5. 本地构建（可选，需要 macOS）

```bash
brew install xcodegen
xcodegen generate
./scripts/typecheck.sh
./scripts/build-unsigned.sh      # 需要 Xcode
./scripts/package-ipa.sh
```

---

## 6. 已知限制（请务必读）

1. **本仓库尚未在真实 macOS Runner 上跑过**：作者这边只有 Android 手机 + aarch64 Linux 容器，
   没有 macOS/Xcode，也没有你的 GitHub 账号，无法替你触发 CI。已做的验证见 `docs/排错.md` 顶部的「本次实际验证」。
2. 免费 Apple ID 签的 App **7 天过期**；有效期完全由你用的证书决定，与这个工程无关。
3. App 名称/图标沿用系统默认（没放 AppIcon）；要改图标往 `Resources/` 里加 Asset Catalog 再在 `project.yml` 里配置。
4. 未做后台蓝牙（`UIBackgroundModes`），App 退到后台后连接会被系统挂起，属预期行为。
5. 蓝牙相关功能只能在真机验证，模拟器没有 BLE。

---

## 7. 功能边界（与 Android 版一致，未删改）

蓝牙扫描/连接、FF00/FF01/FF02、20B 分片写、0x23 双布局解析、0x85 流水解析、
云端发码/登录、`/device/info/mac` 设备识别、`rateOrder` 下单、`0x21` 开阀、`0x22` 关阀、
**关阀后断开重连再采集**、上传拿 clData、AES 解出清账码写 `0x86`、底部常驻实时日志。

---

## 8. 实际构建验证（2026-11-30）

本工程已在 GitHub 托管 Runner 上**真实编译通过**：

| 项 | 结果 |
|---|---|
| Runner | `macos-15`（`macos-14` 在该仓库报 `The configuration 'macos-14-arm64-us-xl' is not supported`，已换成 15） |
| Xcode | 16.4 / iPhoneOS 18.5 SDK |
| Swift 类型检查 | 通过（`swiftc -typecheck`） |
| 编译 | `BUILD SUCCEEDED`，`-O -whole-module-optimization`，arm64 |
| 产物 | `WaterValve-unsigned.ipa`（约 173 KB，`Payload` 内 604 KB 可执行文件，无 `_CodeSignature`） |
| 产物校验 | Info.plist：`com.eta.watervalve` / 1.0.0 / MinimumOSVersion 15.0 / 两个蓝牙权限键 / ATS 仅放行局域网 / arm64 + bluetooth-le |

### 构建过程中修掉的两个真实问题

1. **Runner 标签**：`macos-14` 在该账号下解析成 `macos-14-arm64-us-xl` 并直接 cancelled，改用 `macos-15` 后才正常排队执行。
2. **Info.plist 被冲掉**：XcodeGen 的 `info:` 指令是**生成** plist 而不是引用，生成时把手写的蓝牙权限键全丢了（产物里 `NSBluetoothAlwaysUsageDescription` 为 None，装上会没有蓝牙权限）。
   改为 `INFOPLIST_FILE: Resources/Info.plist` + `GENERATE_INFOPLIST_FILE: NO` 后恢复正常。

> 仓库默认 **public**：私有仓库在该账号下拿不到 macOS runner。代码里没有任何密钥，公开是安全的；
> 若改回私有，构建大概率会被取消。
