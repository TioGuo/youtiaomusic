# 移动端音频功能说明与复测

适用于 `master` 分支上的鸿蒙、Android 和 iOS 客户端。发布验收沿用 [六端清单](roadmap.md)，下列步骤用于构建与真机复测。

## 从源码构建

在仓库根目录使用 Node.js 24 执行 `npm ci` 和 `npm run mobile:audio`，再构建各平台。生成的 `fingerprint.html` 包含桌面端锁定版本的网易云音乐指纹引擎，以及从 `src/shared/automix.ts` 转译嵌入的共享 AutoMix 规划核心和本地节拍分析脚本。更新依赖、`src/shared/automix.ts` 或 `apps/shared/audio.js` 后重新生成。Android 和 iOS 内部构建工作流会自动执行此步骤。

- 鸿蒙用 DevEco Studio 打开 `apps/harmony`，安装 ohpm 依赖并配置本机签名。系统声音通过 NDK 的 `OH_AVScreenCapture` 获取，后台识曲通过 `audioRecording` 长时任务保活。如需开启鸿蒙原生 ARM64 AI Stem 人声增强，先在仓库根目录执行 `npm run harmony:ort` 拉取预编译 `libonnxruntime.so`（不会纳入 Git 体积），再正常构建签名；应用内可在「设置 → AutoMix 智能衔接 → Stem AI 人声增强模型」手动下载并校验 28.3 MB `UVR_MDXNET_3_9662.onnx`。工程压缩包已附带生成的 HTML，签名配置留在本机。
- Android 在 `apps/android` 用 JDK 21 和 Gradle 9.9.4（AGP 9.5.3 / `compileSdk 37.1`）执行 `gradle :app:assembleDebug :app:testDebugUnitTest`。
- iOS 在 `apps/ios` 执行 `xcodegen generate`。真机需要给主应用和 `MusicCapture` 扩展配置同一开发团队、各自的签名及 App Group `group.com.youtiaomusic.app`。模拟器包无法安装在 iPhone 上。

## 复测

1. 下载有权保存的 MP3 和 FLAC 各一首，导出到系统文件或音乐目录。检查歌名、艺人、专辑、封面和时长。旧下载也从导出入口复测。断网时检查已有封面是否保留。M4A 直接复制。写入会重建 ID3 和 Vorbis 文本标签，额外的原始字段可能丢失，保留源文件。
2. 首页搜索框右侧点声波图标打开识曲毛玻璃面板。先在另一播放器播放允许捕获的歌曲，关闭麦克风输入，选「系统声音」并完成授权。Android 需要录音权限和系统投射授权；鸿蒙授权后切回后台播放音乐时持续保活不中断；iOS 点广播按钮，选油条音乐识曲，约十二秒后返回。核对匹配列表、播放与加入队列。分别再测取消、拒绝授权、静音和受保护内容，确认没有继续采集或自动改用麦克风。
3. 分别选择「麦克风」和「本地文件」。麦克风采集约十二秒，文件取前 12 MiB，在设备端解码并生成指纹。测试至少两秒有声的 MP3、FLAC 和 WAV。需要完整文件才能解码的容器可能失败。匹配请求向网易云音乐提交指纹和长度。iOS 扩展暂存系统音频供主应用读取，识曲流程结束时清理。
4. 设置中打开「AutoMix 智能衔接」，选 2、4 或 6 秒（原先关闭淡化时默认用 4 秒）。鸿蒙端可在「设置 → AutoMix 智能衔接」查看内置本地节拍引擎就位状态与实时预取/分析进度条。让两首超过 30 秒的完整歌曲自然切换，提前至少 26 秒开始播放。检查横竖屏进度条发光、提示、歌词、锁屏控制和下一首进度。再测暂停、拖动、移除下一首、单曲循环、试听和定时播完本首。关闭 AutoMix 后复核原淡化设置。

移动端 AutoMix 共享桌面端 `src/shared/automix.ts` 规划引擎，并通过 `src/shared/stem-four.ts` 共享四轨分离、WSOLA 变速和桥接 WAV 交接核心，分别读取当前曲尾与下一首开头各至多 2 MiB（支持 FLAC 尾段补齐 STREAMINFO 解码），执行静音跳过、尾段主歌收尾检测、和声色度匹配与响度均衡，并同步输出曲目 BPM 与 Camelot 调性缓存在本地（最多 500 首）。在设置或播放队列顶部开启「自动顺滑排歌」后，切歌、播放歌单或新完成节拍分析时自动按 BPM 与调性重排待播队列（播放中自动锁定下一首以防打断正在准备的混音）。速度差在 ±8% 内时执行对拍衔接，8%–25% 区间执行平滑桥接变速，其余情况执行等功率交叉淡化。弱节拍、变速歌曲、网络延迟与播放器调速支持会影响效果；分析失败时回退基础节拍或四轨 DSP 交叉淡化，下一首未就绪时沿用单轨淡化。Beat This! ONNX 神经网络模型当前仅桌面端提供，移动端使用本地内置频谱节拍引擎（无需下载模型）。
