package com.youtiaomusic.app

import android.annotation.SuppressLint
import android.app.*
import android.content.Context
import android.content.Intent
import android.media.*
import android.media.projection.*
import android.util.Base64
import android.webkit.WebView
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material.icons.rounded.GraphicEq
import androidx.compose.material.icons.rounded.Mic
import androidx.compose.material.icons.rounded.MusicNote
import androidx.compose.material.icons.rounded.VolumeUp
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.scale
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Dialog
import kotlinx.coroutines.*
import org.json.JSONTokener
import kotlin.coroutines.resume

// Android requires a running projection service before getMediaProjection.
class ProjectionService : Service() {
  companion object {
    var ready: CompletableDeferred<MediaProjection>? = null
  }

  override fun onBind(intent: Intent?) = null
  override fun onStartCommand(intent: Intent?, flags: Int, id: Int): Int {
    val channel = "recognition"
    getSystemService(NotificationManager::class.java).createNotificationChannel(
      NotificationChannel(channel, "听歌识曲", NotificationManager.IMPORTANCE_LOW))
    startForeground(71, Notification.Builder(this, channel)
      .setSmallIcon(android.R.drawable.ic_media_play).setContentTitle("正在识别系统声音").build())
    val pending = ready
    if (intent == null || pending == null || !pending.isActive) {
      stopSelf()
      return START_NOT_STICKY
    }
    try {
      val projection = getSystemService(MediaProjectionManager::class.java)
        .getMediaProjection(Activity.RESULT_OK, intent) ?: error("系统声音授权失败")
      if (!pending.complete(projection)) projection.stop()
    } catch (e: Exception) {
      pending.completeExceptionally(e)
      stopSelf()
    }
    return START_NOT_STICKY
  }
}

@SuppressLint("MissingPermission")
private suspend fun captureAudio(projection: MediaProjection?): ByteArray = withContext(Dispatchers.IO) {
  val format = AudioFormat.Builder().setSampleRate(48000)
    .setChannelMask(AudioFormat.CHANNEL_IN_MONO).setEncoding(AudioFormat.ENCODING_PCM_16BIT).build()
  val builder = AudioRecord.Builder().setAudioFormat(format).setBufferSizeInBytes(96000)
  if (projection == null) builder.setAudioSource(MediaRecorder.AudioSource.MIC)
  else builder.setAudioPlaybackCaptureConfig(AudioPlaybackCaptureConfiguration.Builder(projection)
    .addMatchingUsage(AudioAttributes.USAGE_MEDIA).addMatchingUsage(AudioAttributes.USAGE_GAME)
    .addMatchingUsage(AudioAttributes.USAGE_UNKNOWN).build())
  val recorder = builder.build()
  val job = currentCoroutineContext().job
  val callback = object : MediaProjection.Callback() {
    override fun onStop() { job.cancel() }
  }
  try {
    projection?.registerCallback(callback, android.os.Handler(android.os.Looper.getMainLooper()))
    recorder.startRecording()
    val bytes = ByteArray(12 * 48000 * 2)
    var offset = 0
    while (offset < bytes.size) {
      ensureActive()
      val n = recorder.read(bytes, offset, bytes.size - offset, AudioRecord.READ_NON_BLOCKING)
      check(n >= 0)
      offset += n
      delay(25)
    }
    bytes
  } finally {
    projection?.unregisterCallback(callback)
    recorder.release()
  }
}

private suspend fun WebView.js(code: String): String = suspendCancellableCoroutine { c ->
  evaluateJavascript(code) { if (c.isActive) c.resume(it ?: "null") }
}

@SuppressLint("SetJavaScriptEnabled")
internal suspend fun audioScript(context: Context, bytes: ByteArray, rate: Int, command: String): String {
  val browser = WebView(context)
  try {
    browser.settings.javaScriptEnabled = true
    browser.settings.blockNetworkLoads = true
    browser.loadUrl("file:///android_asset/fingerprint.html")
    while (browser.js("typeof appendAudio") != "\"function\"") delay(60)
    var offset = 0
    while (offset < bytes.size) {
      val count = minOf(65536, bytes.size - offset)
      val chunk = Base64.encodeToString(bytes, offset, count, Base64.NO_WRAP)
      browser.js("appendAudio('$chunk')")
      offset += count
    }
    browser.js("$command($rate)")
    while (true) {
      delay(80)
      val value = JSONTokener(browser.js("answer")).nextValue() as? String
      if (!value.isNullOrEmpty()) return value
    }
  } finally {
    browser.destroy()
  }
}

@SuppressLint("SetJavaScriptEnabled")
internal suspend fun planMixScript(
  context: Context,
  outBytes: ByteArray,
  outWindowStartSec: Double,
  outDurationSec: Double,
  inBytes: ByteArray,
  inDurationSec: Double,
  fadeSec: Int
): String {
  val browser = WebView(context)
  try {
    browser.settings.javaScriptEnabled = true
    browser.settings.blockNetworkLoads = true
    browser.loadUrl("file:///android_asset/fingerprint.html")
    while (browser.js("typeof planMix") != "\"function\"") delay(60)
    suspend fun push(data: ByteArray) {
      browser.js("chunks = []; answer = ''")
      var offset = 0
      while (offset < data.size) {
        val count = minOf(65536, data.size - offset)
        val chunk = Base64.encodeToString(data, offset, count, Base64.NO_WRAP)
        browser.js("appendAudio('$chunk')")
        offset += count
      }
    }
    suspend fun awaitAnswer(): String {
      while (true) {
        delay(80)
        val value = JSONTokener(browser.js("answer")).nextValue() as? String
        if (!value.isNullOrEmpty()) return value
      }
    }
    push(outBytes)
    browser.js("storeOutgoing($outWindowStartSec, $outDurationSec)")
    if (awaitAnswer() != "ok") return "none"
    push(inBytes)
    browser.js("planMix($inDurationSec, $fadeSec)")
    return awaitAnswer()
  } finally {
    browser.destroy()
  }
}

@SuppressLint("SetJavaScriptEnabled")
internal suspend fun planAndRenderFourStemMixScript(
  context: Context,
  outBytes: ByteArray,
  outWindowStartSec: Double,
  outDurationSec: Double,
  inBytes: ByteArray,
  inDurationSec: Double,
  fadeSec: Int
): Pair<String, ByteArray?> {
  val browser = WebView(context)
  try {
    browser.settings.javaScriptEnabled = true
    browser.settings.blockNetworkLoads = true
    browser.loadUrl("file:///android_asset/fingerprint.html")
    while (browser.js("typeof planMix") != "\"function\"") delay(60)
    suspend fun push(data: ByteArray) {
      browser.js("chunks = []; answer = ''")
      var offset = 0
      while (offset < data.size) {
        val count = minOf(65536, data.size - offset)
        val chunk = Base64.encodeToString(data, offset, count, Base64.NO_WRAP)
        browser.js("appendAudio('$chunk')")
        offset += count
      }
    }
    suspend fun awaitAnswer(): String {
      while (true) {
        delay(80)
        val value = JSONTokener(browser.js("answer")).nextValue() as? String
        if (!value.isNullOrEmpty()) return value
      }
    }
    push(outBytes)
    browser.js("storeOutgoing($outWindowStartSec, $outDurationSec)")
    if (awaitAnswer() != "ok") return "none" to null
    push(inBytes)
    browser.js("planMix($inDurationSec, $fadeSec)")
    val rawPlan = awaitAnswer()
    if (rawPlan == "none") return "none" to null
    val parts = rawPlan.split(",")
    if (parts.size < 8) return rawPlan to null
    val kind = parts[0]
    val outStart = parts[1].toDoubleOrNull() ?: return rawPlan to null
    val inStart = parts[2].toDoubleOrNull() ?: return rawPlan to null
    val dur = parts[3].toDoubleOrNull() ?: return rawPlan to null
    val rate = parts[4].toDoubleOrNull() ?: 1.0
    val loudness = parts[5].toDoubleOrNull() ?: 1.0
    val bassSwap = parts.getOrNull(10)?.toDoubleOrNull() ?: 0.5
    val vocalClash = parts.getOrNull(11)?.toDoubleOrNull() ?: 0.0
    val vocalDuck = parts.getOrNull(12)?.trim() == "1"
    val exactWinStart = parts.getOrNull(13)?.toDoubleOrNull() ?: outWindowStartSec
    val outLocalStart = (outStart - exactWinStart).coerceAtLeast(0.0)
    val safeKind = if (kind == "beatmatch" || kind == "bridge") kind else "crossfade"
    val bridgeWav = withTimeoutOrNull(8500L) {
      browser.js(
        "renderFourStemBridgeWav($outLocalStart, $inStart, $dur, 0.5, '$safeKind', $rate, $bassSwap, $loudness, $vocalClash, ${if (vocalDuck) 1 else 0})"
      )
      val b64 = awaitAnswer()
      if (b64 == "none" || b64.length < 128) null else runCatching { Base64.decode(b64, Base64.DEFAULT) }.getOrNull()
    }
    return rawPlan to bridgeWav
  } finally {
    browser.destroy()
  }
}

@Composable
fun RecognitionButton(model: MusicModel, accent: Color) {
  val context = LocalContext.current
  val scope = rememberCoroutineScope()
  var open by remember { mutableStateOf(false) }
  var system by remember { mutableStateOf(false) }
  var status by remember { mutableStateOf("") }
  var job by remember { mutableStateOf<Job?>(null) }
  fun start(uri: android.net.Uri? = null, grant: Intent? = null) {
    if (!open) return
    job = scope.launch {
      try {
        status = if (uri == null) "正在听 · 12 秒" else "正在读取音频"
        val data = withTimeout(25000) {
          when {
            uri != null -> withContext(Dispatchers.IO) {
              val stream = context.contentResolver.openInputStream(uri) ?: error("无法读取所选音频")
              stream.use { input ->
                val result = java.io.ByteArrayOutputStream()
                val buf = ByteArray(65536)
                while (true) {
                  ensureActive()
                  val n = input.read(buf)
                  if (n < 0) break
                  result.write(buf, 0, n)
                  if (result.size() >= 12 * 1024 * 1024) break
                }
                result.toByteArray()
              }
            }
            grant == null -> captureAudio(null)
            else -> {
              val pending = CompletableDeferred<MediaProjection>()
              ProjectionService.ready = pending
              val service = Intent(context, ProjectionService::class.java)
              try {
                context.startForegroundService(grant.setClass(context, ProjectionService::class.java))
                val projection = pending.await()
                try { captureAudio(projection) } finally { projection.stop() }
              } finally {
                pending.cancel()
                ProjectionService.ready = null
                context.stopService(service)
              }
            }
          }
        }
        status = "正在匹配…"
        val key = withTimeout(20000) { audioScript(context, data, if (uri == null) 48000 else 0, "analyze") }
        if (':' !in key) {
          status = if (key == "silent") "没有采集到足够的声音" else "无法解码音频"
          return@launch
        }
        val songs = Catalog.matchAudio(key)
        if (songs.isEmpty()) status = "没有找到匹配，请换一段试试"
        else {
          model.showMatches(songs)
          open = false
        }
      } catch (e: Exception) {
        status = "识别未完成，请检查授权、音源或网络"
      } finally {
        job = null
      }
    }
  }
  val file = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { it?.let { start(uri = it) } }
  val screen = rememberLauncherForActivityResult(ActivityResultContracts.StartActivityForResult()) {
    if (it.resultCode == Activity.RESULT_OK && it.data != null) start(grant = it.data)
    else status = "已取消系统授权"
  }
  val permission = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { allowed ->
    if (!allowed) status = "未授权录音"
    else if (system) screen.launch(context.getSystemService(MediaProjectionManager::class.java).createScreenCaptureIntent())
    else start()
  }
  fun close() { open = false; job?.cancel() }
  IconButton(
    onClick = { status = ""; open = true },
    modifier = Modifier.size(34.dp)
  ) {
    Icon(Icons.Rounded.GraphicEq, contentDescription = "听歌识曲", tint = accent, modifier = Modifier.size(21.dp))
  }
  if (open) {
    val busy = job != null
    val pulse by rememberInfiniteTransition(label = "recPulse").animateFloat(
      initialValue = 0.94f,
      targetValue = 1.18f,
      animationSpec = infiniteRepeatable(tween(820), RepeatMode.Reverse),
      label = "recScale"
    )
    Dialog(onDismissRequest = { close() }) {
      Column(
        Modifier
          .fillMaxWidth()
          .clip(RoundedCornerShape(28.dp))
          .background(appColors().bgSecondary)
          .border(0.9.dp, appColors().borderStrong, RoundedCornerShape(28.dp))
          .padding(20.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(16.dp)
      ) {
        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
          Column(Modifier.weight(1f)) {
            Text("听歌识曲", color = appColors().textPrimary, fontWeight = FontWeight.Bold, fontSize = 18.sp)
            Text("设备端提取声纹，仅上传指纹匹配", color = appColors().textMuted, fontSize = 12.sp)
          }
          IconButton(
            onClick = { close() },
            modifier = Modifier.size(32.dp).clip(CircleShape).background(appColors().surfaceSubtle)
          ) {
            Icon(Icons.Rounded.Close, null, tint = appColors().textMuted, modifier = Modifier.size(18.dp))
          }
        }

        Box(Modifier.size(116.dp), contentAlignment = Alignment.Center) {
          Box(
            Modifier
              .size(104.dp)
              .scale(if (busy) pulse else 1f)
              .clip(CircleShape)
              .background(accent.copy(alpha = if (busy) 0.22f else 0.10f))
          )
          Box(
            Modifier
              .size(76.dp)
              .shadow(if (busy) 24.dp else 14.dp, CircleShape, false, accent, accent)
              .clip(CircleShape)
              .background(accent)
              .clickable(enabled = !busy) { system = true; permission.launch(android.Manifest.permission.RECORD_AUDIO) },
            contentAlignment = Alignment.Center
          ) {
            if (busy) CircularProgressIndicator(Modifier.size(30.dp), color = appColors().onAccent, strokeWidth = 3.dp)
            else Icon(Icons.Rounded.GraphicEq, null, tint = appColors().onAccent, modifier = Modifier.size(32.dp))
          }
        }

        Text(
          status.ifEmpty { "选择下方音源开始识别，或点音波直接内录" },
          color = if (busy) appColors().textPrimary else appColors().textSecondary,
          fontSize = 13.sp,
          textAlign = TextAlign.Center
        )

        if (busy) {
          Box(
            Modifier
              .fillMaxWidth()
              .height(44.dp)
              .clip(RoundedCornerShape(22.dp))
              .background(appColors().statusDangerBg)
              .clickable { close() },
            contentAlignment = Alignment.Center
          ) {
            Text("停止识别", color = appColors().statusDanger, fontSize = 14.sp, fontWeight = FontWeight.Bold)
          }
        } else {
          Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            RecognizeSourceCard(Icons.Rounded.VolumeUp, "系统声音", "内录识别", accent, Modifier.weight(1f)) {
              system = true; permission.launch(android.Manifest.permission.RECORD_AUDIO)
            }
            RecognizeSourceCard(Icons.Rounded.Mic, "麦克风", "环境听歌", accent, Modifier.weight(1f)) {
              system = false; permission.launch(android.Manifest.permission.RECORD_AUDIO)
            }
            RecognizeSourceCard(Icons.Rounded.MusicNote, "本地文件", "音频文件", accent, Modifier.weight(1f)) {
              file.launch(arrayOf("audio/*"))
            }
          }
        }
      }
    }
  }
}

@Composable
private fun RecognizeSourceCard(
  icon: ImageVector,
  title: String,
  subtitle: String,
  accent: Color,
  modifier: Modifier = Modifier,
  onClick: () -> Unit
) {
  Column(
    modifier
      .clip(RoundedCornerShape(18.dp))
      .background(appColors().surfaceSubtle)
      .border(0.7.dp, appColors().borderSubtle, RoundedCornerShape(18.dp))
      .clickable(onClick = onClick)
      .padding(vertical = 14.dp, horizontal = 6.dp),
    horizontalAlignment = Alignment.CenterHorizontally,
    verticalArrangement = Arrangement.spacedBy(8.dp)
  ) {
    Box(
      Modifier.size(40.dp).clip(CircleShape).background(appColors().surfaceElevated),
      contentAlignment = Alignment.Center
    ) {
      Icon(icon, null, tint = accent, modifier = Modifier.size(20.dp))
    }
    Column(horizontalAlignment = Alignment.CenterHorizontally) {
      Text(title, color = appColors().textPrimary, fontSize = 13.sp, fontWeight = FontWeight.Bold)
      Text(subtitle, color = appColors().textMuted, fontSize = 11.sp)
    }
  }
}
