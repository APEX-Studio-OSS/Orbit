package com.orbit.apex

import android.app.Application
import android.content.ClipboardManager
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.media.ExifInterface
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File

/** Only debug instrumentation has a comparison endpoint. No text leaves it. */
class ProbeApplication : Application(), EngineObserver {
    override fun attach(engine: FlutterEngine) {
        MethodChannel(engine.dartExecutor.binaryMessenger, "orbit/fixture").setMethodCallHandler { call, reply ->
            when (call.method) {
                "match" -> {
                    val clip = getSystemService(ClipboardManager::class.java)?.primaryClip
                    reply.success(clip != null && clip.itemCount == 1 &&
                        clip.description.extras?.getBoolean("android.content.extra.IS_SENSITIVE") == true &&
                        clip.getItemAt(0).text?.toString() == call.arguments)
                }
                "avatar" -> reply.success(runCatching { checkPhoto() }.getOrDefault(false))
                else -> reply.notImplemented()
            }
        }
    }

    private fun checkPhoto(): Boolean {
        check(runCatching { AvatarDecoder.decode(byteArrayOf(0, 1, 2)) }.isFailure)
        val photo = File.createTempFile("fixture", ".jpg", cacheDir)
        try {
            val bitmap = Bitmap.createBitmap(48, 32, Bitmap.Config.ARGB_8888)
            photo.outputStream().use { check(bitmap.compress(Bitmap.CompressFormat.JPEG, 90, it)) }
            ExifInterface(photo.path).apply {
                setAttribute(ExifInterface.TAG_ORIENTATION, "6")
                setAttribute(ExifInterface.TAG_ARTIST, "OrbitSyntheticOnly")
                saveAttributes()
            }
            val plain = AvatarDecoder.decode(photo.readBytes())
            val output = BitmapFactory.decodeByteArray(plain, 0, plain.size)
            check(output.width == 32 && output.height == 48)
            check(!String(plain, Charsets.ISO_8859_1).contains("OrbitSyntheticOnly"))
            val wide = ByteArrayOutputStream()
            val huge = Bitmap.createBitmap(16001, 1, Bitmap.Config.ARGB_8888)
            check(huge.compress(Bitmap.CompressFormat.PNG, 100, wide))
            check(runCatching { AvatarDecoder.decode(wide.toByteArray()) }.isFailure)
            check(runCatching { AvatarDecoder.decode(ByteArray(8 * 1024 * 1024 + 1)) }.isFailure)
            return true
        } finally {
            photo.delete()
        }
    }

}
