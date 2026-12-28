# 健身管家（fitmate）

手机端 AI 健身管理应用：**AI 生成一周训练计划 · 拍照识别食物卡路里 · 体重管理 · 微信一键备份到电脑**。

📖 完整使用说明见 [docs/使用手册.md](docs/使用手册.md)。

数据全部保存在手机本地（SQLite），不注册、不上传；换手机或手机故障时，通过备份文件即可完整恢复。

## 功能

| 模块 | 说明 |
| --- | --- |
| 今日 | 热量环（摄入/预算）、三大营养素进度、今日训练卡片、体重快捷记录 |
| 饮食 | 拍照 / 相册 / 文字描述 → AI 估算热量与蛋白质/脂肪/碳水 → 确认入账；常吃食物库自动沉淀；按 Mifflin-St Jeor 公式计算每日预算 |
| 训练 | AI 结合身体档案 + 近 7 天摄入热量 + 体重趋势生成周计划；逐组打卡执行；历史记录；多计划保存切换 |
| 器材库 | 49 件常见器材：统一风格动作演示插画（CC0）、使用教程、常见错误，与训练动作名联动 |
| 体重 | 记录与折线趋势图、目标体重进度 |
| 备份 | 一键备份全部数据为 `.fitbak`（zip 包，**不含 API Key**）；经微信「文件传输助手」发送到电脑；恢复时手机微信里点开文件「用其他应用打开」即可；另有局域网网页直传备用通道 |

## AI 接口

支持任何 **OpenAI 兼容** 的服务，App 内预置快速填充：

- DeepSeek：`https://api.deepseek.com`（Key 在 platform.deepseek.com）
- 智谱 GLM：`https://open.bigmodel.cn/api/paas/v4`（Key 在 bigmodel.cn）
- OpenCode Go：`https://opencode.ai/zen/go/v1`（Key 在 opencode.ai/auth，自动附带会话请求头）
- OpenAI 或任意兼容中转站

两个模型槽位可分别指定（可混搭）：**拍照识别食物**用视觉模型（如 glm-4.6v / DeepSeek 视觉模型），**生成训练计划**用文本模型（如 deepseek-chat / glm-4.6）。API Key 只存在手机 App 内，不进代码仓库。

## 构建 APK

推送代码到 GitHub 后，`Build APK` 工作流自动执行 analyze + test + build，在 Actions 运行页下载 `fitmate-apk`；也可以本地执行：

```bash
flutter build apk --release
```

### 发布签名（v1.2.0 起）

- 发布构建使用固定密钥库签名，CI 从仓库 `Settings → Secrets and variables → Actions` 读取：
  `ANDROID_KEYSTORE_BASE64`（PKCS12 base64）、`ANDROID_KEYSTORE_PASSWORD`、`ANDROID_KEY_ALIAS`、`ANDROID_KEY_PASSWORD`、
  `ANDROID_CERT_SHA256`（期望发布证书 SHA-256，**64 位小写十六进制、无冒号无空格**，tag 构建必填，构建后由 `apksigner` 比对）。
- 工作流在 `Prepare release signing` 步骤还原 `android/fitmate-release.p12` 与 `android/key.properties`（均已 gitignore）；
  **tag `v*` 构建若 Secrets 不完整会直接失败**，不会把 debug 签名 APK 挂到 Release。
- 本地缺少 `android/key.properties` 时 `android/app/build.gradle.kts` 回退 debug 签名（仅 `flutter run --release`，不可用于发布）。
- 密钥库离线备份与证书指纹记录在工作区根（**fitmate 仓库外**）的 `release-signing/`（**不入库**；仓库 `.gitignore` 也已忽略 `/release-signing/`、`*.p12`、`*.jks`、`*.keystore`、`key.properties` 防误提交）；丢失密钥会导致后续版本无法覆盖升级。
- 历史说明：v1.0.0 / v1.1.0 由 CI 每次重新生成的 debug 密钥签名，彼此不能覆盖安装；v1.2.0 起统一为同一发布证书。

## 构建 iOS（未签名 IPA）

推送代码到 `main`、打 `v*` tag 或手动触发 `Build iOS IPA (unsigned)` 工作流，CI 在 macOS 上执行 `flutter build ios --release --no-codesign`，在 Actions 运行页下载 `fitmate-ios-unsigned-ipa`（`Payload/Runner.app` 结构的未签名 `.ipa`）。

未签名 IPA 不能直接安装到 iPhone：需 Apple 开发者账号签名（推荐上传 TestFlight），或 Windows 上用 Sideloadly 配合免费 Apple ID 自签（7 天过期，每周重签）。iOS 工程位于 `ios/`，Bundle ID 为 `com.mysr310.fitmate`；AppIcon 与启动图沿用现有翡翠绿品牌图（web/icons 与 Android launch_logo）。

## 本地开发

```bash
flutter pub get
dart run build_runner build --delete-conflicting-outputs   # drift 代码生成
flutter analyze
flutter test
flutter run -d chrome                                      # Web 冒烟测试
```

## 技术栈

Flutter · Riverpod · Drift(SQLite) · dio · fl_chart · image_picker · share_plus · file_picker · shelf（局域网传输） · qr_flutter · archive（备份打包）

## 目录速览

```
lib/
  ai/          AI 客户端、提示词、容错 JSON 解析、服务
  core/        主题、通用组件与工具（日期/枚举/格式化）
  data/db/     Drift 表与应用数据库
  services/    热量预算、备份恢复、局域网传输、照片存储
  ui/          今日 / 饮食 / 训练 / 体重 / 我的 五个模块页面
test/          解析容错、热量计算、备份恢复往返的单元测试
.github/workflows/build.yml   CI 自动出 APK
```
