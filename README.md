<p align="center">
  <img src="Design/AppIcon/master_icon.png" width="128" alt="双韵 Duotone 图标">
</p>

<h1 align="center">双韵 · Duotone</h1>

<p align="center">Apple Music × 网易云音乐双源聚合播放器 · AI 智能排歌 · 为 iPhone Duo 与 iOS 27.2 原生打造</p>

## 核心特性

- **双账号无缝融合**：同时登录 **Apple Music**（网页登录 + MusicKit JS 桥接，免付费开发者账号）与 **网易云音乐**（官方网页接口 + 本机扫码 / 局域网电脑浏览器扫码 / Cookie 导入）。账号凭证全部加密保存在本机 Keychain，退出即彻底清空痕迹。
- **跨平台红心与混合歌单**：把 Apple Music 曲库与网易云专属歌曲放进同一个混合歌单中连播；点赞红心支持回写原平台；单输入框并行搜索双平台曲库。
- **AI 歌单导演台**：内置 Gemini / DeepSeek / OpenAI / OpenRouter 与自定义 OpenAI 兼容接口配置，提供 5 种专业排歌情绪曲线 + 自然语言自定义导演指令，展示排歌前后能量曲线对比图，100% 校验防丢歌、防幻觉，并支持一键撤销还原。
- **三态融合高级视觉舞台（60/120Hz Metal）**：
  - **流光液态（Aura Glass）**：实时提取专辑封面 4 主色，驱动 Metal 流体网格 + iOS 26/27 液态玻璃。
  - **精密黑胶（Hi-Fi Atelier）**：致敬 Braun / Teenage Engineering，微纹旋转黑胶、物理联动唱臂与双声道 LED VU 电平表。
  - **艺术舞台（Shader Stage）**：3 款音频频谱驱动 Metal 着色器（极光流沙 / 水墨涟漪 / 星尘微光）+ 网易云逐字歌词（YRC）与双语翻译。
- **iPhone Duo 三姿态原生适配（iOS 27.2）**：通过 `reservedRegions(kind: .division / .occlusion)` 与 `.onHingeChange`，在 **外屏合盖**、**内屏完全展开双栏（≥160°）** 与 **半折叠桌面态（上下折 / 左右折）** 之间无缝切换，音频与渲染零中断。

---

## Windows 云端打包 + OneDuo 免费装机教程

本项目专为 **无 Mac 的 Windows 用户** 优化，已内置 GitHub Actions 云端自动构建未签名 `.ipa` 工作流：

1. 在 GitHub 上新建一个仓库（公开或私有均可），将本项目推送上去：
   ```powershell
   git init
   git add .
   git commit -m "feat: initial Duotone release"
   git branch -M main
   git remote add origin https://github.com/<你的用户名>/Duotone.git
   git push -u origin main
   ```
2. 打开 GitHub 仓库的 **Actions** 页面，等待 `Build Unsigned iOS IPA (OneDuo / Sideload)` 自动运行完成（约 5–8 分钟，自动执行 `swift test` 并编译 Release `arm64`）。
3. 在运行结果底部 **Artifacts** 中下载 `Duotone-unsigned-ipa.zip`，解压得到 `Duotone-main-unsigned.ipa`。
4. 在 Windows 上打开 **OneDuo**（[oneduo.app](https://oneduo.app)），导入 `.ipa` 并使用自己的免费 Apple ID 签名安装到你的 iPhone Duo（支持到期自动续签）。

> 若推送形如 `v1.0.0` 的 Git Tag，工作流还会自动创建 GitHub Release 并附带 `.ipa` 直链下载。

---

## 本地校验（Windows）

在推送至 GitHub 前，可在 Windows 本地运行静态与逻辑校验脚本：

```powershell
python scripts/verify_project.py
```

---

## 免责声明

- 本项目为个人学习与技术研究用途的第三方音乐聚合客户端，与 Apple Inc.、Apple Music、网易云音乐及其运营公司**没有任何隶属、合作或授权关系**。
- 所有账号凭证与 AI API Key 仅加密保存在使用者本机 Keychain；本软件不破解任何加密音频格式、不绕过会员付费或地区版权限制、不内置也不分发任何受版权保护的音频内容。
- 使用者需自行遵守各平台服务条款与当地法律法规。

---

## 开源协议（License）

本项目基于 [MIT License](LICENSE) 开源。
