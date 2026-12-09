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
Sources/App.swift            入口
Sources/ContentView.swift    界面 + 交互逻辑
Sources/Extractor.swift      链接解析（抖音 / TikTok / 小红书 / 直链）
.github/workflows/build.yml  GitHub Actions 自动打包
```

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