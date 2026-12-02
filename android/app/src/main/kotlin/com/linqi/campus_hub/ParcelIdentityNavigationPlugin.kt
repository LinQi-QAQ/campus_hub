package com.linqi.campus_hub

import android.graphics.Bitmap
import android.net.Uri
import android.webkit.CookieManager
import android.webkit.WebResourceError
import android.webkit.WebResourceRequest
import android.webkit.WebResourceResponse
import android.webkit.WebView
import android.webkit.WebViewClient
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugins.webviewflutter.WebViewFlutterAndroidExternalApi
import java.io.ByteArrayInputStream
import java.lang.ref.WeakReference

/** Applies the identity page's HTTPS rule to both main and child frame navigation. */
class ParcelIdentityNavigationPlugin : FlutterPlugin {
    private lateinit var channel: MethodChannel
    private val views = mutableMapOf<Long, WeakReference<WebView>>()

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel = MethodChannel(binding.binaryMessenger, channelName)
        channel.setMethodCallHandler { call, result ->
            val id = call.argument<Number>("id")?.toLong()
            if (id == null) {
                result.error("invalid_webview", "Expected a WebView identifier", null)
                return@setMethodCallHandler
            }
            when (call.method) {
                "attach" -> {
                    val view = WebViewFlutterAndroidExternalApi.getWebView(binding, id)
                    val pattern = call.argument<String>("invalidUrlPattern")
                    if (view == null || pattern == null) {
                        result.error("unavailable_webview", "Identity WebView is unavailable", null)
                        return@setMethodCallHandler
                    }
                    val events = MethodChannel(binding.binaryMessenger, "$channelName/events/$id")
                    view.settings.domStorageEnabled = true
                    view.settings.allowFileAccess = false
                    view.settings.allowContentAccess = false
                    CookieManager.getInstance().setAcceptCookie(true)
                    CookieManager.getInstance().setAcceptThirdPartyCookies(view, true)
                    view.webViewClient = IdentityClient(events, Regex(pattern, RegexOption.IGNORE_CASE))
                    view.setDownloadListener(null)
                    views[id] = WeakReference(view)
                    result.success(null)
                }
                "detach" -> {
                    release(id)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun release(id: Long) {
        views.remove(id)?.get()?.let { view ->
            view.settings.javaScriptEnabled = false
            view.stopLoading()
            view.webViewClient = WebViewClient()
        }
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        views.keys.toList().forEach(::release)
        channel.setMethodCallHandler(null)
    }

    companion object {
        private const val channelName = "com.linqi.campus_hub/parcel_identity_navigation"
    }
}

private class IdentityClient(
    private val events: MethodChannel,
    private val invalidUrl: Regex,
) : WebViewClient() {
    override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest): Boolean =
        !(!request.isForMainFrame && request.url.toString() == "about:blank") &&
            !allows(request.url.toString())

    @Suppress("DEPRECATION", "OVERRIDE_DEPRECATION")
    override fun shouldOverrideUrlLoading(view: WebView, url: String): Boolean = !allows(url)

    override fun shouldInterceptRequest(view: WebView, request: WebResourceRequest): WebResourceResponse? =
        if (request.isForMainFrame && !allows(request.url.toString())) {
            WebResourceResponse(
                "text/plain", "UTF-8", 403, "Forbidden", emptyMap(),
                ByteArrayInputStream(ByteArray(0)),
            )
        } else null

    override fun onPageStarted(view: WebView, url: String?, favicon: Bitmap?) {
        if (url != null) events.invokeMethod("started", url)
    }

    override fun onPageFinished(view: WebView, url: String?) {
        CookieManager.getInstance().flush()
        events.invokeMethod("finished", url)
    }

    override fun doUpdateVisitedHistory(view: WebView, url: String?, isReload: Boolean) {
        events.invokeMethod("history", url)
    }

    override fun onReceivedError(view: WebView, request: WebResourceRequest, error: WebResourceError) {
        if (request.isForMainFrame) events.invokeMethod("mainFrameError", request.url.toString())
    }

    private fun allows(url: String): Boolean {
        if (invalidUrl.containsMatchIn(url)) return false
        val uri = Uri.parse(url)
        val authority = uri.encodedAuthority ?: return false
        if (!uri.scheme.equals("https", ignoreCase = true) ||
            uri.host.isNullOrEmpty() ||
            uri.encodedUserInfo != null ||
            authority.contains('@')
        ) return false
        val colonIndex = authority.lastIndexOf(':')
        val bracketEnd = authority.lastIndexOf(']')
        if (colonIndex > bracketEnd) {
            val port = authority.substring(colonIndex + 1).toIntOrNull() ?: return false
            if (port !in 1..65535) return false
        }
        return true
    }
}
