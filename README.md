# 一键去水印（QuShuiYin）

一个 iOS App：把抖音 / TikTok / 小红书的分享链接粘进去，点一下「一键提取」，就能拿到无水印的视频或图片，再一键存到相册。

## 怎么拿到 IPA

1. 把这个文件夹整个上传成一个 GitHub 仓库（名字随便，比如 `qushuiyin`）。
2. 上传后点仓库顶部的 **Actions** 标签。
3. 等「自动打包 IPA」跑完（大概 5～10 分钟，第一次会慢一点）。
4. 跑完后去右侧 **Releases**，下载 `QuShuiYin.ipa`。

> 工作流是 `push` 到 main 分支自动触发的，不用手动点。

## 怎么装到 iPhone

这个是**未签名**的 IPA，需要自签安装：

- **电脑方式（推荐 Sideloadly）**：电脑装 Sideloadly → 数据线连 iPhone → 把 ipa 拖进去 → 填自己的 Apple ID → Start。
- **手机方式（ESign / AltStore）**：手机装 ESign → 导入 ipa → 用 Apple ID 签名 → 安装。
- 装完第一次打开，要去 **设置 → 通用 → VPN与设备管理** 里信任证书。

免费 Apple ID 签名 **7 天过期**，过期后重新签一次就行。

## 目录结构

```
project.yml                  XcodeGen 工程描述
Sources/App.swift            入口（RootView 挂启动动画）
Sources/SplashView.swift     启动动画：粒子引擎 + 三列竖排逐字展开（4 套皮肤）
Sources/ContentView.swift    界面 + 交互逻辑
Sources/Extractor.swift      链接解析（抖音 / TikTok / 小红书 / 直链）
Sources/Assets.xcassets      图标（AppIcon 全套）+ 启动底色 LaunchBackground
splash-preview/              启动动画本地预览（index.html 四方案对照）
.github/workflows/build.yml  GitHub Actions 自动打包
```

## 启动动画皮肤

`Sources/SplashView.swift` 顶部一行切换，当前已定为 **B · 霓虹夜航**：

```swift
static let active: SplashSkin = .neon   // .gold / .neon / .paper / .meteor
```

四套皮肤差异（对应 `splash-preview/` 的 A / B / C / D）：

| 皮肤 | 字体 | 特效 |
|---|---|---|
| `.gold` 金箔墨夜 | 宋体 Bold | 金箔渐变字、暖金浮尘，无拖尾 |
| `.neon` 霓虹夜航 ★ | 苹方 UltraLight | 冷蓝粒子 + 16pt 拖尾 + 文字呼吸辉光 |
| `.paper` 宣纸水墨 | 楷体 | 米黄底墨字、极慢稀疏粒子 |
| `.meteor` 星尘流光 | 宋体 | 高密度星尘 + 22pt 长拖尾 |

三列文案（左 27.5% / 中 50% / 右 72.5%，顶部高度 19% / 32% / 15.5% 刻意错落）：
`喜爱民谣` → `今生戴花` → `世世漂亮`，依次在第 0.45s / 1.35s / 2.15s 起播，列内逐字 0.105s 递进。


## 支持的链接

| 平台 | 支持情况 |
| --- | --- |
| 抖音（视频 / 图集） | ✅ 无水印 |
| TikTok | ✅ 无水印 |
| 小红书（视频 / 图文） | ✅ |
| 视频直链 `.mp4` / 图片直链 | ✅ |

## 说明

- 解析用的是各平台公开分享页和公开接口，平台改规则时解析可能会失效，届时更新 `Extractor.swift` 即可。
- 请只保存你自己有权保存的内容，别拿去商用或者搬运别人的作品。