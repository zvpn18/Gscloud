package com.gscloud.app

import android.content.Context
import io.flutter.plugin.common.MessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory

class Media3PlayerFactory(codec: MessageCodec<Any>) : PlatformViewFactory(codec) {
    override fun create(context: Context, viewId: Int, args: Any?): PlatformView {
        @Suppress("UNCHECKED_CAST")
        val parameters = args as? Map<String, Any?> ?: emptyMap()
        val url = parameters["url"] as? String ?: ""
        val title = parameters["title"] as? String ?: "GSCloud"
        return Media3PlayerView(context, url, title)
    }
}
