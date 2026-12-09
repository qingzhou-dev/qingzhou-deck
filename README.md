# 轻舟影院 · Qingzhou Deck

基于 Flutter 与 `media_kit` (`libmpv`) 构建的跨平台观影客户端，对接 [`qingzhou-dock`](https://github.com/qingzhou-dev/qingzhou-dock) 私人媒体库服务。

## 主要功能

- **认证与权限**：服务器连通性探测、首次初始化管理员设置、JWT 登录与多用户 RBAC 媒体库权限。
- **首页聚合**：Hero 精选推荐、继续观看、下一集（自动跳过特典并支持跨季）、最近入库、我的媒体库快捷入口。
- **媒体库浏览与筛选**：支持按媒体库、观看进度（未观看 / 观看中 / 已观看）、类型、流派、发行年份、匹配状态筛选与排序，支持分页加载与原位进度刷新。
- **详情与关联探索**：电影 / 剧集 / 分季 / 单集详情、多片源版本与音视频/外挂字幕流展示、BDMV 原盘 `.m2ts` 清单解析、系列合集、演职员目录与个人作品页。
- **原生播放与进度同步**：基于 `media_kit` 拉取视频流与外挂字幕（`.ass` / `.srt` / `.vtt`），支持续播定位、音轨与字幕切换、倍速调节、音画同步微调（`audio-delay`）、硬/软解切换、下一集连播与自动播放进度上报。

## 开发与构建

```bash
# 安装依赖
flutter pub get

# 代码检查与单元测试
flutter analyze
flutter test

# 运行 Web 调试
flutter run -d chrome

# 编译 Android 分架构 APK（手机推荐 arm64-v8a）
flutter build apk --release --split-per-abi
```

## CI/CD 自动构建与发布

仓库已配置 [GitHub Actions 工作流](.github/workflows/build.yml)：

- **触发时机**：推送或 PR 到 `main` / `dev` 分支时自动运行代码检查、测试与多平台构建；在 GitHub 发布 `Release`（或手动触发 `workflow_dispatch`）时自动打包全平台产物。
- **自动产出安装包**（发布 Release 时自动附带 `SHA256SUMS.txt` 并上传至 Release 附件）：
  - Android：`qingzhou-deck-arm64-v8a-release.apk`、`qingzhou-deck-armeabi-v7a-release.apk`、`qingzhou-deck-x86_64-release.apk`、`qingzhou-deck-android-universal.apk`
  - Windows：`qingzhou-deck-windows-x64.zip`
  - macOS：`qingzhou-deck-macos.dmg`
  - Linux：`qingzhou-deck-linux-x64.tar.gz`
- **Android 正式签名（可选）**：未配置 Secrets 时自动使用 debug 签名以便开箱即用；如需使用正式签名，可在仓库 `Settings -> Secrets and variables -> Actions` 中配置：
  - `ANDROID_KEYSTORE_BASE64`（`.jks` 文件的 Base64 编码）
  - `ANDROID_KEYSTORE_PASSWORD`
  - `ANDROID_KEY_ALIAS`
  - `ANDROID_KEY_PASSWORD`
