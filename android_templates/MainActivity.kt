package com.yalkhodary.shaghal

import android.content.Intent
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * بديل ShaghalBridge.swift على أندرويد: بيستقبل الروابط اللي بتتشارك للتطبيق
 * (ACTION_SEND) ويبعتها لـ Dart على نفس القناة اللي بيستخدمها NativeBridge.
 * AudioServiceActivity لازم عشان audio_service يشتغل صح.
 */
class MainActivity : AudioServiceActivity() {
    private val channelName = "com.yalkhodary.shaghal/native"
    private var channel: MethodChannel? = null
    private val pending = mutableListOf<String>()

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val ch = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
        channel = ch
        ch.setMethodCallHandler { call, result ->
            when (call.method) {
                "consumePendingSharedUrls" -> {
                    result.success(ArrayList(pending))
                    pending.clear()
                }
                "consumePendingSharedUrl" -> {
                    result.success(pending.firstOrNull())
                    pending.clear()
                }
                else -> result.notImplemented()
            }
        }
        // الرابط اللي فتح التطبيق لأول مرة بيستنى هنا لحد ما Dart يطلبه
        pending.addAll(extractUrls(intent))
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val urls = extractUrls(intent)
        if (urls.isNotEmpty()) {
            channel?.invokeMethod("onSharedUrls", urls)
        }
    }

    private fun extractUrls(intent: Intent?): List<String> {
        if (intent == null || intent.action != Intent.ACTION_SEND) return emptyList()
        val text = intent.getStringExtra(Intent.EXTRA_TEXT) ?: return emptyList()
        // عشان ما يتعالجش تاني لو الأكتيفيتي اتعمل لها recreate (تدوير الشاشة مثلاً)
        intent.removeExtra(Intent.EXTRA_TEXT)
        // المشاركة غالبًا بتبقى «عنوان + رابط»، فبنطلّع الروابط بس
        return Regex("https?://\\S+")
            .findAll(text)
            .map { it.value.trim().trimEnd(')', ']', '>', ',', '.', '"', '\'') }
            .filter { it.isNotEmpty() }
            .distinct()
            .toList()
    }
}
