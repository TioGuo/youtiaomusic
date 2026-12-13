package com.youtiaomusic.app

import android.graphics.Bitmap
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import com.google.zxing.BarcodeFormat
import com.google.zxing.EncodeHintType
import com.google.zxing.qrcode.QRCodeWriter

fun generateQrBitmap(content: String, sizePx: Int = 512): ImageBitmap? = runCatching {
  val hints = mapOf(EncodeHintType.MARGIN to 1)
  val matrix = QRCodeWriter().encode(content, BarcodeFormat.QR_CODE, sizePx, sizePx, hints)
  val pixels = IntArray(sizePx * sizePx)
  for (y in 0 until sizePx) {
    val rowOffset = y * sizePx
    for (x in 0 until sizePx) {
      pixels[rowOffset + x] = if (matrix.get(x, y)) 0xFF111116.toInt() else 0xFFFFFFFF.toInt()
    }
  }
  val bmp = Bitmap.createBitmap(sizePx, sizePx, Bitmap.Config.ARGB_8888)
  bmp.setPixels(pixels, 0, sizePx, 0, 0, sizePx, sizePx)
  bmp.asImageBitmap()
}.getOrNull()
