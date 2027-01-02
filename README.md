<div align="center">
  <img src="docs/icon.png" width="88" height="88" alt="">
  <h1>油条音乐</h1>
  <p>跨平台第三方网易云音乐客户端（Windows / macOS / Linux / 鸿蒙 / Android / iOS）</p>
  <p>
    <picture>
      <source media="(prefers-color-scheme: dark)" srcset="docs/youtiaostudio-motion-dark.svg">
      <source media="(prefers-color-scheme: light)" srcset="docs/youtiaostudio-motion.svg">
      <img src="docs/youtiaostudio-motion.svg" width="180" alt="youtiaostudio">
    </picture>
  </p>
  <p>
    <img alt="Windows" src="https://img.shields.io/badge/Windows-3578CE?style=flat-square&amp;logo=windows&amp;logoColor=white">
    <img alt="macOS" src="https://img.shields.io/badge/macOS-242938?style=flat-square&amp;logo=apple&amp;logoColor=white">
    <img alt="Linux" src="https://img.shields.io/badge/Linux-242938?style=flat-square&amp;logo=linux&amp;logoColor=FCC624">
    <img alt="HarmonyOS" src="https://img.shields.io/badge/HarmonyOS-0A59F7?style=flat-square&amp;logo=huawei&amp;logoColor=white">
    <img alt="Android" src="https://img.shields.io/badge/Android-242938?style=flat-square&amp;logo=android&amp;logoColor=3DDC84">
    <img alt="iOS" src="https://img.shields.io/badge/iOS-242938?style=flat-square&amp;logo=ios&amp;logoColor=white">
  </p>
  <p>
    <img alt="Electron" src="https://img.shields.io/badge/Electron-242938?style=flat-square&amp;logo=electron&amp;logoColor=9FEAF9">
    <img alt="React" src="https://img.shields.io/badge/React-242938?style=flat-square&amp;logo=react&amp;logoColor=61DAFB">
    <img alt="TypeScript" src="https://img.shields.io/badge/TypeScript-242938?style=flat-square&amp;logo=typescript&amp;logoColor=3178C6">
    <img alt="ArkTS" src="https://img.shields.io/badge/ArkTS-242938?style=flat-square&amp;logoColor=white">
    <img alt="Kotlin" src="https://img.shields.io/badge/Kotlin-242938?style=flat-square&amp;logo=kotlin&amp;logoColor=7F52FF">
    <img alt="Swift" src="https://img.shields.io/badge/Swift-242938?style=flat-square&amp;logo=swift&amp;logoColor=F05138">
    <a href="LICENSE"><img alt="License: MIT" src="https://img.shields.io/badge/License-MIT-2EA44F?style=flat-square"></a>
  </p>
  <p>
    <a href="#移动端预览">移动端预览</a>　·　<a href="#求赞助">求赞助</a>　·　<a href="#全屏歌词">全屏歌词</a>　·　<a href="#播放与下载">播放与下载</a>　·　<a href="#从源码运行">从源码运行</a>　·　<a href="AGENTS.md">贡献指南</a>
  </p>
</div>

![油条音乐首页，展示每日推荐唱片、侧栏歌单和随封面变化的播放器](docs/home.jpg)

打开首页，今天推荐的第一首歌就是唱片封套。点开「每日推荐」或开启「心动模式」开始播放，界面会随系统自动切换浅色/深色并随当前歌曲的封面换色。想听自己的收藏，「我喜欢的音乐」和个人歌单就在左侧。

## 移动端预览

除了 Windows / macOS / Linux 桌面端，油条音乐同时提供原生 **HarmonyOS（ArkTS）**、**Android（Jetpack Compose）** 与 **iOS（SwiftUI）** 客户端，共享封面动态取色、AMLL 逐字歌词与间奏动效、12 秒听歌识曲和跨端四轨 AutoMix 规划引擎。详见[移动端构建与复测说明](docs/mobile-audio.md)。

<div align="center">
  <table>
    <tr>
      <td align="center"><img src="docs/mobile-harmony-lyrics.jpg" width="220" alt="鸿蒙端播放页与封面取色"></td>
      <td align="center"><img src="docs/mobile-android-home.jpg" width="220" alt="Android 端首页与液态玻璃底栏"></td>
      <td align="center"><img src="docs/mobile-ios-home.jpg" width="220" alt="iOS 端首页与液态玻璃底栏"></td>
    </tr>
    <tr>
      <td align="center"><sub>HarmonyOS · 播放页与封面取色</sub></td>
      <td align="center"><sub>Android · 首页与液态底栏</sub></td>
      <td align="center"><sub>iOS · 首页与液态底栏</sub></td>
    </tr>
  </table>
</div>

## 求赞助

如果油条音乐对你有帮助，欢迎扫码支持项目维护。感谢每一份支持。

<div align="center">
  <table>
    <tr>
      <td align="center"><img src="src/renderer/public/sponsor/support-qr-1.jpg" width="220" alt="赞助二维码一"></td>
      <td align="center"><img src="src/renderer/public/sponsor/support-qr-2.jpg" width="220" alt="赞助二维码二"></td>
    </tr>
    <tr>
      <td align="center"><sub>扫码支持</sub></td>
      <td align="center"><sub>备用二维码</sub></td>
    </tr>
  </table>
</div>

## 全屏歌词

点击播放器**左下角的小封面**展开歌词。带有时间标记的字词会随歌声逐渐点亮。对唱时，两个声部左右分开，即使同时开唱，也各自跟随自己的进度。全屏歌词底栏左侧同样提供红心、收藏到歌单和下载按钮。

![全屏歌词页，展示 AMLL 逐字高亮、左右对唱和中文翻译](docs/lyrics.jpg)

<sub>两张截图均来自实际客户端，使用演示账号、虚构曲目和示例歌词。</sub>

- **自动匹配与动效**　默认自动优先使用 [AMLL TTML DB](https://github.com/amll-dev/amll-ttml-db) 逐字歌词，歌曲 ID 未命中时按歌名、艺人、专辑与时长自动匹配，未找到时无缝回退网易云歌词，并自动过滤作曲、风格、BPM、版权声明等元数据与异常时间戳。前奏及长句间自动展开三点逐点进度动效，歌词列表上下带自然淡入淡出渐变。
- **看译文**　封面下方可独立开关翻译（译）和罗马音（音）。逐字高亮、对唱分行和译文取决于歌词文件中的标注。
- **跳到某句**　点击歌词即可跳转。播放时手动滚动，停下约 2 秒后自动回到当前句。按 <kbd>Esc</kbd> 或点左上角箭头收起歌词。

## 播放与下载

无需登录即可搜索和播放公开曲目。要同步收藏和每日推荐，点右上角「扫码登录」，用网易云音乐 App 扫码确认。登录会话在本机加密保存，退出登录后清除。

| 想做什么 | 在哪里操作 |
| --- | --- |
| 找歌、艺人与专辑 | 按 <kbd>Ctrl</kbd> + <kbd>K</kbd> 搜索歌曲、艺人或歌单。点艺人名进入主页，支持切换「**热门歌曲 / 全部歌曲 / 专辑**」三个分页；点歌曲列表、歌词页或艺人页中的专辑均可进入独立**专辑详情页**（展示封面、发行日期、曲目数、简介并支持整张播放或加入队列）。 |
| 听歌识曲 | 点搜索框右侧的声波图标，支持识别电脑正在播放的声音、麦克风输入或本地音频文件，命中后可直接播放或加入队列。 |
| 开启心动模式 | 在首页「每日推荐」旁或侧栏「我喜欢的音乐」右侧点击心动按钮开启；心动模式下自动锁定播放方式，退出或切换歌单后恢复。 |
| 私人 FM 与场景切换 | 在桌面端侧栏/首页或鸿蒙端首页（放大的「每日推荐」卡片下方、「心动模式」同排并列，使用独立收音机图标）点「私人 FM」**直接开始播放并展开播放界面**；支持 **默认推荐 / 熟悉 / 探索** 与 **专注 / 运动 / 深夜** 6 种模式/场景一键切换并**自动记忆上次所选场景**。模式与场景说明、「换一批」及「不喜欢并切歌」统一收纳在播放界面内（鸿蒙端在 FM 模式下顶栏自动将「封面/歌词」与模式切换胶囊合并居中并配备弹性开关动画，播放栏左侧提供不喜欢按钮；桌面端播放栏与全屏播放页同步提供不喜欢按钮、换一批与带说明的场景切换弹窗）。 |
| 调整队列 | 点歌曲旁的加号加入队列。右下角打开队列会定位到当前歌曲，向上滚动可重播前面的歌，向下查看待播歌曲；队列顶部或「设置 → 播放」可开启「自动顺滑排歌」（桌面端与鸿蒙 / Android / iOS 全端支持），播放歌单、切歌或完成节拍分析后自动按 BPM 与调性优化待播顺序。 |
| 重听歌曲 | 打开左侧栏的「最近播放」，点歌重播。每个账号和游客各自在本机保留最近 100 首。点加号可加入队列，点 × 只移除播放记录。 |
| 切换播放方式 | 点上一首左侧的按钮，依次切换顺序、列表循环、单曲循环和随机播放。随机模式下点「播放歌单 / 播放全部」会随机选首曲开播。 |
| 调整音质 | 在队列按钮左侧选择标准、极高、无损或 Hi-Res。播放器显示实际返回的音质。 |
| 自动混音与音量均衡 | 在「设置 → 播放」开启「AutoMix 智能衔接」或「**音量均衡**」。音量均衡会在播放时结合网易云曲目增益与实时 RMS 响度分析自动平滑平衡不同歌曲的音量差异（同时支持峰值余量保护）；AutoMix 播放时可在同一位置查看下一次切歌采用的衔接方式。 |
| 听歌打卡 | 在「设置 → 听歌打卡」开启，仅按实际播放时长累计（暂停不计入、拖动进度不虚增）并在切歌或播完时同步 NCM 播放记录；桌面端支持在「**NCBL 加密接口**」（ChaCha20 + RSA 密钥封装 + Zstd 压缩）与「**标准打卡接口**」之间切换，鸿蒙端同步支持标准协议打卡。 |
| 多端协同播放 | 点播放栏右侧（或手机播放页右上角）的设备图标打开 Spotify 风格**设备选择器**。仅支持局域网直连，同 Wi-Fi 下自动发现设备，默认需输入 6 位配对码或扫码配对（在受信任的家庭网络下也可手动开启「局域网免码直连」一键切换主播放设备并无缝接力进度，开启后重启自动保留）；**登录同一网易云账号的设备支持一键「拉入协同（本机主控）」**，可在手机直接把电脑拉入协同（或反向操作）而无需手动操作另一台设备；协同连接意外断开时自动切回本机并暂停播放；实时双向同步进度、音质、心动模式与**红心喜欢状态**，支持多端「一起听（同步出声）」。 |
| 歌曲评论 | 在桌面播放栏或全屏歌词页点气泡图标，鸿蒙端点播放控制下方的「评论」，Android 和 iOS 在播放页顶部点气泡图标。游客可查看热门和最新评论，登录网易云音乐后可发表、回复、点赞或取消点赞。评论区始终对应打开时的歌曲。 |
| 显式内容标记 | 桌面端与鸿蒙 / Android / iOS 均按网易云官方标记显示统一的中性灰实底圆角 `E` 徽标（移动端列表位于艺人名前、播放页紧贴歌名右侧）；局域网协同同步保留该标记，下载 MP3 / FLAC 时自动写入标准 `ITUNESADVISORY=1` 标签。 |
| 收藏或下载 | 红心同步「我喜欢的音乐」。点红心旁的「收藏到歌单」选择自建歌单。点下载按钮可选择标准、极高、无损或 Hi-Res 音质，文件保存在系统下载目录下的 `油条音乐` 文件夹。 |
| 批量管理歌曲 | 打开歌单，点「批量管理」。勾选歌曲、按住 <kbd>Shift</kbd> 连选或全选后，可以加入队列、收藏到歌单或选择音质批量下载。在自建歌单和「我喜欢的音乐」中还可以确认移除。按 <kbd>Esc</kbd> 退出选择。 |
| 外观与播放设置 | 点右上角账号旁的齿轮图标打开「设置」，可切换主题模式（跟随系统 / 浅色 / 深色）、开启**后台播放（关闭窗口最小化到系统托盘）**、开关并调节音频淡入淡出时长、设置默认播放与下载音质、打开下载目录或一键复制诊断日志。桌面端窗口缩窄至 `≤ 920px` 时自动折叠侧栏（点击展开为磨砂浮层抽屉，跳转或按 <kbd>Esc</kbd> 自动收起），并同步精简顶栏与底部播放栏。 |

下载时会写入可用的歌曲标签（含音轨号、碟号、发行年份、流派）、显式内容标记（`ITUNESADVISORY`）和专辑封面。旧文件缺少信息时，可在侧栏「下载」里点「补全标签」。

> 可播放范围、试听时长、音质和下载权限由网易云音乐按当前账号和曲目授权决定。

### 自动检查更新与动态封面

Windows 桌面端启动后会自动检查 GitHub Releases，每 6 小时复查一次。发现新版本时，右下角会显示更新提示，也可以在“设置 → 更新”中立即检查并打开发布页。

桌面端与 HarmonyOS、Android、iOS 播放页支持网易云动态封面。登录后按歌曲 ID 请求网易云的 `/song/dynamic/cover` 真实视频资源，使用原生视频组件静音循环播放，没有动态资源或播放失败时回退静态专辑图。动态封面默认开启，在“设置 → 外观”可以关闭。

### AutoMix 智能衔接

AutoMix 默认关闭。在 **设置 → 播放 → Beat This! 节拍模型** 中可以提前下载约 15 MB 的[模型文件](https://huggingface.co/nilsbc/beat-this-onnx)，也可以等开启 AutoMix 后首次遇到适合混音的曲目时自动下载。

AutoMix 默认使用内置 DSP 将衔接窗口实时分成「鼓 / 贝斯 / 人声 / 其他」四轨，桌面端、HarmonyOS、Android 与 iOS 使用同一套交接增益和桥接 WAV 核心。桌面端与 HarmonyOS 还可在 **设置 → 播放 → Stem AI 人声增强模型** 中手动下载约 28 MB 的 [UVR5 MDX-Net 模型](https://huggingface.co/notabilia/uvr5-models)，下载后会优先增强人声分离，未下载时仍使用本地四轨 DSP。

下载时可查看进度条、百分比和已接收的 MB 数。关闭设置不会中断下载。文件保存并通过校验后，显示绿色勾选和「已下载」。失败时可点「重试」，已经校验通过的文件会保留。

播放器预取当前曲尾和下一曲开头的片段，各分析最多 40 秒，音频不会上传给模型服务。模型不可用时改用本地频谱分析；已分析曲目的 BPM 与 Camelot 调性会缓存在本地，供队列中的「顺滑排歌」使用。

自动切歌时，播放器会跳过开头或结尾的静音、按 ITU-R K-weighting 感知响度对齐音量，并结合人声活跃度避让双人声冲突，根据节拍稳定性和速度差选择衔接方式。

- **保音调对拍**　在半速或倍速折算后，速度差不超过 8% 且重拍匹配时，在重拍前以平滑余弦斜坡将当前曲尾过渡至目标速度，让下一曲保持原速；检测到双人声重叠时自动缩短重叠并在 1.8 kHz 轻度让位。
- **回声扫频衔接**　速度差超过 8% 且不超过 25% 时，在紧凑的 2 小节共同重拍窗口内以高通扫频配合节拍同步回声淡出当前曲，避免双速鼓点冲突。
- **等功率交叉淡化**　拍点不稳定、速度差过大或缺少合适的重拍时，按感知响度渐变衔接。

两首歌混音时，普通页面和歌词页的播放键上方会显示「AutoMix」，进度条同步发光。

开启 AutoMix 后，淡入淡出会自动开启并锁定，时长仍可调节。遇到短于 50 秒的歌曲、试听、单曲循环、音源不支持分段读取或分析未及时完成时，自动切歌会使用常规淡入淡出。关闭 AutoMix 后，淡入淡出开关恢复之前的设置。

## 从源码运行

准备 **Windows x64、Node.js 24 和 Git**，在 PowerShell 中运行以下命令。客户端已集成网易云音乐 API，无需单独启动服务。

```powershell
git clone https://github.com/TioGuo/youtiaomusic.git
cd youtiaomusic
npm.cmd ci
npm.cmd run dev
```

### 构建安装包

```powershell
npm.cmd run dist
```

打包完成后，运行 `release/youtiaomusic-<版本>-x64.exe` 安装。

推送与 `package.json` 版本对应的 `v*` 标签会触发 [GitHub Actions](.github/workflows/release.yml) 在 Windows 上检查类型、运行测试、构建并发布安装包。发布说明优先使用 [docs/releases](docs/releases) 下的同名 Markdown 文件。手动运行工作流时，选择分支可只验证构建。

v0.2.0 的六端内部构建不走单独发布 Windows 的流程。查看[验收表和后续待办](docs/roadmap.md)。

<details>
<summary><strong>开发命令与发布前检查</strong></summary>

| 命令 | 用途 |
| --- | --- |
| `npm.cmd run lint` | 使用 Biome 检查代码规范 |
| `npm.cmd run typecheck` | 检查 TypeScript 类型 |
| `npm.cmd test` | 运行播放队列、歌词匹配、逐字高亮、诊断日志与移动端音频测试 |
| `npm.cmd run build` | 检查类型并将应用构建到 `out/` |
| `npm.cmd start` | 预览已构建的桌面应用 |

在 Windows x64 上安装打包产物后，逐项验证。

- [ ] 以游客身份搜索歌曲、艺人和歌单，验证播放、拖动进度、队列、播放模式和音质切换。
- [ ] 开启 AutoMix，检查自然切歌、暂停、拖动进度、切换队列和试听曲目，确认不会重复切歌或残留上一首的声音。
- [ ] 用测试账号扫码登录，重启后确认会话恢复、个人歌单和红心同步。
- [ ] 下载一首已获授权的歌曲，用本地播放器检查标签和封面。
- [ ] 在常规窗口和窄窗口下检查全屏歌词、对唱高亮和播放队列弹窗。
- [ ] 检查二维码过期、断网、无歌词和曲目不可播时的提示与恢复操作。

</details>

## 致谢

AutoMix 使用 [Beat This!](https://github.com/CPJKU/beat_this)、本地频谱节拍分析、内置四轨 DSP，以及可选的 [Ultimate Vocal Remover MDX-Net](https://github.com/Anjok07/ultimatevocalremovergui) 和 [ONNX Runtime Web](https://github.com/microsoft/onnxruntime) 人声增强，通过 [Signalsmith Stretch](https://github.com/Signalsmith-Audio/signalsmith-stretch) 保音调变速。四轨分离与交接增益由 `src/shared/stem-four.ts` 共享到桌面端、HarmonyOS、Android 与 iOS。详见[许可说明](src/renderer/public/automix-licenses.txt)。

感谢 [NeteaseCloudMusicApi (MFC-Creations)](https://github.com/MFC-Creations/NeteaseCloudMusicApi) 提供接口封装，[AMLL TTML DB](https://github.com/amll-dev/amll-ttml-db) 社区贡献逐字歌词，以及 [node-taglib-sharp](https://github.com/benrr101/node-taglib-sharp) 提供音频标签读写支持。

## 开源协议

油条音乐的原创代码采用 [MIT 许可证](LICENSE)。第三方依赖、模型和其他资源遵循各自的许可条款。
