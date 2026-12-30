package dev.qingzhou.dock

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        flutterEngine.platformViewsController.registry.registerViewFactory(
            "dev.qingzhou.dock/exoplayer_view",
            ExoPlayerViewFactory(flutterEngine.dartExecutor.binaryMessenger),
        )
    }
}
