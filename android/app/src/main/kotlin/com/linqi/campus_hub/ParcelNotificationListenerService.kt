package com.linqi.campus_hub

import android.app.Notification
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification
import java.text.Normalizer

class ParcelNotificationListenerService : NotificationListenerService() {
    override fun onNotificationPosted(sbn: StatusBarNotification) {
        val notification = sbn.notification
        if (sbn.packageName == packageName || sbn.isOngoing ||
            notification.flags and Notification.FLAG_GROUP_SUMMARY != 0 ||
            notification.category == Notification.CATEGORY_SYSTEM ||
            !ParcelNotificationQueue.isEnabled(this)) return

        // The listener receives all notifications granted by Android. Only known
        // messaging and parcel publishers are eligible for content inspection.
        val source = parcelSources[sbn.packageName] ?: return
        val extras = notification.extras ?: return
        val fields = listOf(
            Notification.EXTRA_TITLE,
            Notification.EXTRA_TEXT,
            Notification.EXTRA_BIG_TEXT,
            Notification.EXTRA_SUB_TEXT,
        ).mapNotNull { extras.getCharSequence(it)?.take(400)?.toString()?.trim() }
            .filter(String::isNotEmpty)
            .distinct()
        val text = Normalizer.normalize(fields.joinToString("\n"), Normalizer.Form.NFKC)
            .replace(url, " ")
            .replace(longIdentifier, " ")
            .replace(horizontalSpace, " ")
            .trim()
        if (text.isEmpty() || sensitive.containsMatchIn(text)) return
        val accepted = text.take(400).trimEnd { Character.isHighSurrogate(it) }
        if (!pickupContext.containsMatchIn(accepted) ||
            !(hasCode(labeledCode, accepted) ||
                (arrival.containsMatchIn(accepted) && hasCode(shelfCode, accepted)))) return

        if (ParcelNotificationQueue.offer(this, source, accepted, sbn.postTime)) {
            ParcelCapturePlugin.notifyAvailable()
        }
    }

    private fun hasCode(pattern: Regex, text: String) = pattern.findAll(text).any { match ->
        val code = match.groupValues[1].filterNot(Char::isWhitespace)
        code.any(Char::isDigit) && !dateCode.matches(code)
    }

    companion object {
        private val parcelSources = mapOf(
            "com.android.mms" to "短信",
            "com.google.android.apps.messaging" to "短信",
            "com.samsung.android.messaging" to "短信",
            "com.huawei.message" to "短信",
            "com.android.messaging" to "短信",
            "com.miui.sms" to "短信",
            "com.miui.mms" to "短信",
            "com.coloros.mms" to "短信",
            "com.oplus.mms" to "短信",
            "com.vivo.mms" to "短信",
            "com.cainiao.wireless" to "菜鸟",
            "com.taobao.taobao" to "淘宝",
            "com.xunmeng.pinduoduo" to "拼多多",
            "com.jd.jdmobile" to "京东",
            "com.sf.activity" to "顺丰",
            "com.fcbox.hivebox" to "丰巢",
        )
        private val sensitive = Regex("验证码|校验码|动态码|动态密码|支付密码|登录确认|登录验证|扣款|余额|消费通知|转账|交易成功")
        private val pickupContext = Regex("驿站|快递柜|智能柜|代收点|自提点|京东派|丰巢|兔喜|妈妈驿站|近邻宝|包裹|快递|菜鸟|多多买菜")
        private val arrival = Regex("已到|到达|存放|放入|领取|取件|取货|自提|代收")
        private const val compound = """[A-Za-z0-9]{1,6}(?:\s*-\s*[A-Za-z0-9]{1,6}){1,3}"""
        private val labeledCode = Regex(
            """(?:取件码|取货码|提货码|开箱码|开柜码|提取码|凭码|取件密码|密码)\s*[:=为是]?\s*[【「『("\[\s]*($compound|[A-Za-z0-9]{4,10})(?![A-Za-z0-9-]|\s*:\d{2})""",
        )
        private val shelfCode = Regex("""(?:凭|货架)\s*($compound)(?![A-Za-z0-9-])""")
        private val dateCode = Regex("""(?:19|20)\d{2}(?:-?\d{1,2}-?\d{1,2})(?:[01]\d|2[0-3])?""")
        private val url = Regex("""https?://[^\s，。！；]+""", RegexOption.IGNORE_CASE)
        private val longIdentifier = Regex("""(?<![A-Za-z0-9])[A-Za-z]{0,5}\d{11,}(?![A-Za-z0-9])""")
        private val horizontalSpace = Regex("""[ \t]+""")
    }
}
