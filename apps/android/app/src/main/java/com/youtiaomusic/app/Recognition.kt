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
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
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
      val count = minOf(192000, bytes.size - offset)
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
  TextButton(onClick = { status = ""; open = true }) { Text("识曲", color = accent) }
  if (open) AlertDialog(onDismissRequest = { close() }, title = { Text("听歌识曲") },
    text = {
      androidx.compose.foundation.layout.Column {
        Text(status.ifEmpty { "在设备上提取指纹，仅将指纹发送至网易云音乐。" })
        if (job == null) {
          TextButton(onClick = { system = true; permission.launch(android.Manifest.permission.RECORD_AUDIO) }) { Text("系统声音") }
          TextButton(onClick = { system = false; permission.launch(android.Manifest.permission.RECORD_AUDIO) }) { Text("麦克风") }
          TextButton(onClick = { file.launch(arrayOf("audio/*")) }) { Text("本地文件") }
        }
      }
    }, confirmButton = { TextButton(onClick = { close() }) { Text("取消") } })
}
