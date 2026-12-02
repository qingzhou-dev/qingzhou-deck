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
