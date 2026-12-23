<div align="center">
  <img src="web/icons/Icon-512.png" width="96" height="96" alt="漫匣 Manxia 图标" />

  <h1>漫匣 · Manxia</h1>

  <p>
    <strong>为 120Hz 纯白实体书廊而生的开源漫画阅读器 —— 精装 3D 书脊书架、AI 竖排气泡翻译、端侧 GPU 超分、离线分镜聚焦与私有漫库。</strong>
  </p>

  <p>
    <a href="https://github.com/LexianLix/manxia/releases/latest"><img src="https://img.shields.io/github/v/release/LexianLix/manxia?style=flat-square&color=E5483F&label=Release" alt="Latest Release" /></a>
    <a href="https://github.com/LexianLix/manxia/releases"><img src="https://img.shields.io/github/downloads/LexianLix/manxia/total?style=flat-square&color=161618&label=Downloads" alt="GitHub Downloads" /></a>
    <img src="https://img.shields.io/badge/Android-7.0%2B%20·%20120Hz-161618?style=flat-square&logo=android&logoColor=white" alt="Android 7.0+ 120Hz" />
    <img src="https://img.shields.io/badge/Flutter-Impeller%20%2B%20GLSL-1A636E?style=flat-square&logo=flutter&logoColor=white" alt="Flutter Impeller" />
    <a href="https://github.com/LexianLix/manxia/actions/workflows/ci.yml"><img src="https://img.shields.io/github/actions/workflow/status/LexianLix/manxia/ci.yml?branch=main&style=flat-square&label=CI" alt="CI Status" /></a>
    <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-52525B?style=flat-square" alt="MIT License" /></a>
  </p>

  <p>
    <a href="README_EN.md">English</a> ·
    <a href="#界面预览">界面预览</a> ·
    <a href="#核心能力">核心能力</a> ·
    <a href="https://github.com/LexianLix/manxia/releases/latest"><strong>下载 Android APK</strong></a> ·
    <a href="#技术架构">技术架构</a> ·
    <a href="docs/PLUGINS.md">插件开发</a> ·
    <a href="docs/USER_GUIDE.md">使用指南</a> ·
    <a href="CHANGELOG.md">更新日志</a>
  </p>
</div>

---

> **为什么做漫匣？** 许多漫画应用把阅读器做成了堆满弹窗与暗黑遮罩的爬虫列表。**漫匣**回归「书房与单行本」的本质：默认采用**纯白画廊视觉**（可选暗夜模式），原生解锁 Android **120Hz / 144Hz 高刷**与虚拟化懒加载滚动，把**精装布面烫金 3D 书脊**、**实体翻开过场**、**条漫 1:1 贴合竖排 AI 翻译**、**文字保护型 GPU 超分**、**离线分镜聚焦**、**高光定格艺术卡**以及 **Wi-Fi 传书 / Komga / OPDS 私有漫库**整合进一款克制、流畅、本地优先的开源阅读器。

---

## 界面预览

<table>
  <tr>
    <td align="center" width="25%"><img src="docs/images/v090-bookroom.png" alt="纯白画廊书房与追更速递" /><br /><sub><b>纯白书房 &amp; 追更速递</b></sub></td>
    <td align="center" width="25%"><img src="docs/images/v090-3d-spines.png" alt="实体精装布面烫金 3D 书脊书架" /><br /><sub><b>精装布面烫金 3D 书脊</b></sub></td>
    <td align="center" width="25%"><img src="docs/images/v090-discovery.png" alt="极简白底发现页与多源聚合" /><br /><sub><b>纯净画廊发现页</b></sub></td>
    <td align="center" width="25%"><img src="docs/images/v090-detail.png" alt="详情页与横向紧凑话数网格" /><br /><sub><b>作品详情 &amp; 横向话数</b></sub></td>
  </tr>
  <tr>
    <td align="center" width="25%"><img src="docs/images/v090-ai-translate.png" alt="AI 竖排漫画气泡 1:1 贴合翻译" /><br /><sub><b>AI 1:1 竖排气泡翻译</b></sub></td>
    <td align="center" width="25%"><img src="docs/images/v090-highlights.png" alt="高光定格画廊与典藏艺术分享卡" /><br /><sub><b>高光定格 &amp; 艺术分享卡</b></sub></td>
    <td align="center" width="25%"><img src="docs/images/v090-wifi-opds.png" alt="Wi-Fi 无线传书与 Komga/OPDS 私有漫库" /><br /><sub><b>Wi-Fi 传书 &amp; OPDS 漫库</b></sub></td>
    <td align="center" width="25%"><img src="docs/images/v090-me-hub.png" alt="AI 能力中心与本地书库设置" /><br /><sub><b>AI 能力中心 &amp; 书库管理</b></sub></td>
  </tr>
</table>

---

## 核心能力

### 1. 旗舰阅读与 120Hz 性能引擎
- **原生 120Hz / 144Hz 满帧解锁**：Android 端启动自动协商最高刷新率模式；书架采用全虚拟化 `SliverGrid` 懒加载，移除滚动期实时重绘模糊，滑动零卡顿。
- **实体精装 3D 书脊与翻开过场**：书库支持 **封面网格 / 3D 布面烫金书脊** 无缝切换，长按书脊拖拽重排；从书房与追更速递点入作品时触发 3D 封面翻开过渡。
- **全形态阅读与实体单行本双页**：支持横向分页、竖向分页、连续条漫与宽屏双页；双页模式支持**封面单页偏移**（`[0], [1,2], [3,4]...`）、**实体书脊中缝阴影**，并自动识别宽幅跨页大图（`宽 > 高 × 1.12`）独享整屏，绝不从中间劈裂。
- **离线分镜聚焦（Guided Panel View）**：内置纯端侧沟槽识别引擎 `ComicPanelDetector`，支持日漫从右到左（RTL）与欧美漫从左到右（LTR）顺序，小屏手机可逐格 120Hz 丝滑缩放阅读。

### 2. AI 实时漫画翻译 & 端侧 GPU 超分
- **AI 气泡翻译 2.0（BYOK）**：按每页 `PagePicture` 精确 1:1 贴合图片矩形（条漫长图滚动绝不漂移）；支持**日漫竖排 CJK 排版**、**气泡边缘纸色自动采样融合**（暗底框自动反白字）、**每本书专属术语与人名词典**（自动注入 Prompt 保证长篇译名一致）、**整话后台批量预译**（2 路并发、灵动岛进度与随时取消）、**点按气泡微调译文与一键入库词典**，以及持久化磁盘 LRU 缓存。兼容 OpenAI / Gemini / DeepSeek 等 OpenAI 协议视觉模型。
- **文字保护型 GPU 超分辨率着色器**：基于 Flutter `ui.ImageFilter.shader` 精确物理像素管线与对比度自适应锐化（CAS），显著提升老旧低清扫描图的线条与网点清晰度，不糊字、不产生黑边重影。

### 3. 收藏整理、定格分享与私有漫库
| 模块 | 能力说明 |
| :--- | :--- |
| **高光定格 & 艺术分享卡** | 阅读器一键「定格」名场面收藏至双列画廊，支持**纯白画廊 / 温润纸页 / 暗夜影院**三套杂志级分享卡导出 3x PNG，并支持点击一键跳回原页续看。 |
| **Wi-Fi 无线传书** | 「我的 → 无线传书与私有漫库」内置轻量局域网 HTTP 服务，电脑浏览器扫码/输址直接拖拽 `.cbz` / `.zip` / `.pdf` 秒传手机书房。 |
| **OPDS 1.2 / Komga / Kavita** | 原生直连个人 NAS 私有漫画服务器，支持目录浏览、认证鉴权与一键下载入库，断网离线畅读。 |
| **多源聚合 & 无感换源** | 内置多源发现、跨源搜索与追更速递；阅读器内一键「换源」自动按话数匹配备用书源并保持当前阅读位置。 |
| **插件商城（API 1 / API 2）** | 支持安装主题、阅读预设、导航布局与 Android JS 漫画源插件，可导入本地包或订阅在线插件仓库。 |
| **本地优先 & WebDAV 同步** | 收藏、进度、评分与笔记全量本机保存，支持 JSON / 完整书库 ZIP 备份与可选 WebDAV 跨设备同步。 |

---

## 下载与安装

支持 **Android 7.0 及以上**。前往 [GitHub Releases](https://github.com/LexianLix/manxia/releases/latest) 的 **Assets** 下载对应架构的安装包：

| 安装包文件名 | 适用设备 | 推荐度 |
| :--- | :--- | :--- |
| `Manxia-*-arm64-v8a.apk` | 绝大多数现代 Android 手机与平板 | **首选推荐** |
| `Manxia-*-armeabi-v7a.apk` | 较老的 32 位 ARM 设备 | 兼容旧机 |
| `Manxia-*-x86_64.apk` | x86_64 平板或桌面模拟器 | 模拟器 / PC |

- **无缝覆盖升级**：相同架构、正式项目签名的版本可直接覆盖安装，完整保留本地书库与阅读进度。
- **应用内检查更新**：打开 **我的 → 关于与更新 → 检查 GitHub 更新** 即可一键获取最新正式版并核验完整性。
- 校验文件（`SHA256SUMS.txt`）与签名说明见 [构建与发布指南](docs/RELEASE.md)。

---

## 技术架构

```mermaid
flowchart LR
    UI["纯白画廊 UI (Flutter Impeller · 120Hz)\n书房 · 3D 书脊 · 发现 · 高光画廊"] --> Reader["旗舰阅读引擎\n分页 / 条漫 / 双页防劈裂 · 分镜聚焦"]
    Reader --> GPU["GLSL GPU 超分\nImageFilter.shader (CAS)"]
    Reader --> AI["AI 气泡翻译引擎\n1:1 贴合 · 竖排 · 纸色采样 · 磁盘缓存"]
    UI --> Sources["内容接入层\n内置源 · JS 插件 · Wi-Fi 传书 · OPDS/Komga"]
    Sources --> Store["本地优先存储层\n书库 / 进度 / 离线章 / 高光定格 / WebDAV"]
```

---

## 从源码构建

项目 CI 使用 **Flutter 3.47+**。Android 构建需要 **JDK 17** 与 **Android SDK**，Web 预览需要 **Node.js 22+**。

```bash
git clone https://github.com/LexianLix/manxia.git
cd manxia
flutter pub get
```

<details>
<summary><strong>Windows 构建 Android 正式包（分架构 APK）</strong></summary>

```powershell
.\tools\Create-Signing.ps1
.\tools\Build-Android.ps1 -Release
```

其他平台的签名配置与分架构构建步骤见 [docs/RELEASE.md](docs/RELEASE.md#自行构建)。

</details>

<details>
<summary><strong>本地启动 Web WASM 预览服务</strong></summary>

Windows 可直接运行 `.\启动预览.ps1 -Rebuild`，或手动执行：

```bash
npm ci --ignore-scripts
node tools/prepare-web.mjs
node tools/plugin-sdk.mjs build
flutter build web --wasm --no-web-resources-cdn
node tools/offline-shell.mjs
node tools/preview.mjs
```

启动后访问 `http://127.0.0.1:4173`。

</details>

<details>
<summary><strong>插件开发与贡献指南</strong></summary>

- **插件系统**：API 1 支持 JSON 声明式扩展（主题、阅读预设、静态源）；API 2 支持 Android JavaScript 漫画源。详见 [插件开发指南](docs/PLUGINS.md) 与 [示例插件](plugins/examples/)。
- **问题反馈**：欢迎在 [Issues](https://github.com/LexianLix/manxia/issues/new/choose) 提交 Bug 或建议，附上应用版本、机型与复现步骤。代码贡献请参考 [CONTRIBUTING.md](CONTRIBUTING.md)。

</details>

---

## 许可与致谢

- 源码基于 [MIT License](LICENSE) 开源。第三方漫画正文、封面与元数据版权归原作者与对应平台所有。
- 视觉与交互设计致敬 [Wenku8_Flutter](https://github.com/mikufoxxx/Wenku8_Flutter)、[Lumi](https://github.com/huangder/Lumi_Books)、[Kototoro](https://github.com/Kototoro-app/Kototoro)、[AndroidLiquidGlass](https://github.com/Kyant0/AndroidLiquidGlass) 与 Apple Human Interface Guidelines。完整第三方开源声明见 [NOTICE](NOTICE)。

---

<p align="center">
  <strong><a href="https://myhexu.xyz/">Lexian</a> 独立作品矩阵</strong><br/>
  <sub>桌面工作台 &amp; 开源教材：</sub>
  <a href="https://github.com/LexianLix/Codara">构川 Codara</a> ·
  <a href="https://github.com/LexianLix/foliora">阅屿 Foliora</a> ·
  <a href="https://github.com/LexianLix/neiora">邻栖 Neiora</a> ·
  <a href="https://github.com/LexianLix/OpenCS-Textbooks">知序 OpenCS</a> ·
  <a href="https://github.com/LexianLix/asteria">Asteria</a><br/>
  <sub>移动应用 &amp; 声场：</sub>
  <a href="https://github.com/LexianLix/ondune">音潋 Ondune</a> ·
  <a href="https://github.com/LexianLix/manxia">漫匣 Manxia</a> ·
  <a href="https://github.com/LexianLix/echora">聆汐 Echora</a> ·
  <a href="https://myhexu.xyz/hexu/">禾序 Hexu</a><br/>
  <sub>AI 工程系统：</sub>
  <a href="https://github.com/LexianLix/PromptMesh">PromptMesh</a> ·
  <a href="https://github.com/LexianLix/CodeVoyager">CodeVoyager</a>
</p>
