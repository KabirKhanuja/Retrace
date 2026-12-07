package `in`.kabirkhanuja.lifecache

import android.Manifest
import android.app.AppOpsManager
import android.app.usage.UsageEvents
import android.app.usage.UsageStatsManager
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Process
import android.provider.Settings
import android.content.ContentUris
import android.content.pm.PackageManager
import android.provider.CalendarContract
import android.provider.Telephony
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * Small native bridge:
 *  - events: reads the phone's calendar provider (Google Calendar and any
 *    other synced account) for a time range, after asking READ_CALENDAR.
 *  - sms: texts in the inbox and sent box for a time range, after asking
 *    READ_SMS. Only raw rows go back; Dart decides what is worth keeping.
 *  - hasMapsKey: whether a Google Maps key was baked into this build.
 */
class MainActivity : FlutterActivity() {
    private var pending: Pair<MethodCall, MethodChannel.Result>? = null
    private var pendingSms: Pair<MethodCall, MethodChannel.Result>? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "retrace/device").setMethodCallHandler { call, result ->
            when (call.method) {
                "hasMapsKey" -> result.success(mapsKey().isNotBlank())
                "geminiKey" -> result.success(metaString("retrace.gemini_key"))
                "usage" -> {
                    if (!hasUsageAccess()) {
                        result.error("no_access", "Usage access is not granted.", null)
                    } else {
                        try {
                            val from = (call.argument<Number>("from") ?: 0).toLong()
                            val to = (call.argument<Number>("to") ?: System.currentTimeMillis()).toLong()
                            result.success(usage(from, to))
                        } catch (e: Exception) {
                            result.error("read", e.message, null)
                        }
                    }
                }
                "openUsageSettings" -> {
                    try {
                        startActivity(Intent(Settings.ACTION_USAGE_ACCESS_SETTINGS, Uri.parse("package:$packageName")))
                    } catch (e: Exception) {
                        try { startActivity(Intent(Settings.ACTION_USAGE_ACCESS_SETTINGS)) } catch (ignored: Exception) {}
                    }
                    result.success(null)
                }
                "events" -> {
                    if (checkSelfPermission(Manifest.permission.READ_CALENDAR) == PackageManager.PERMISSION_GRANTED) {
                        events(call, result)
                    } else {
                        pending = call to result
                        requestPermissions(arrayOf(Manifest.permission.READ_CALENDAR), 41)
                    }
                }
                "sms" -> {
                    if (checkSelfPermission(Manifest.permission.READ_SMS) == PackageManager.PERMISSION_GRANTED) {
                        sms(call, result)
                    } else {
                        pendingSms = call to result
                        requestPermissions(arrayOf(Manifest.permission.READ_SMS), 42)
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun onRequestPermissionsResult(code: Int, permissions: Array<out String>, grants: IntArray) {
        super.onRequestPermissionsResult(code, permissions, grants)
        if (code == 42) {
            val (call, result) = pendingSms ?: return
            pendingSms = null
            if (grants.isNotEmpty() && grants[0] == PackageManager.PERMISSION_GRANTED) {
                sms(call, result)
            } else {
                result.error("no_access", "SMS access was not granted.", null)
            }
            return
        }
        if (code != 41) return
        val (call, result) = pending ?: return
        pending = null
        if (grants.isNotEmpty() && grants[0] == PackageManager.PERMISSION_GRANTED) {
            events(call, result)
        } else {
            result.error("denied", "Calendar access was not granted.", null)
        }
    }

    private fun hasUsageAccess(): Boolean {
        val ops = getSystemService(Context.APP_OPS_SERVICE) as AppOpsManager
        val mode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            ops.unsafeCheckOpNoThrow(AppOpsManager.OPSTR_GET_USAGE_STATS, Process.myUid(), packageName)
        } else {
            @Suppress("DEPRECATION")
            ops.checkOpNoThrow(AppOpsManager.OPSTR_GET_USAGE_STATS, Process.myUid(), packageName)
        }
        return if (mode == AppOpsManager.MODE_DEFAULT) {
            checkCallingOrSelfPermission(Manifest.permission.PACKAGE_USAGE_STATS) == PackageManager.PERMISSION_GRANTED
        } else {
            mode == AppOpsManager.MODE_ALLOWED
        }
    }

    /** Foreground app sessions: resumed/paused pairs, merged across short gaps. */
    private fun usage(from: Long, to: Long): List<Map<String, Any?>> {
        val usm = getSystemService(Context.USAGE_STATS_SERVICE) as UsageStatsManager
        val events = usm.queryEvents(from, to)
        val home = Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_HOME)
        val launchers = packageManager.queryIntentActivities(home, 0).map { it.activityInfo.packageName }.toSet()
        fun skip(p: String) = p == packageName || p in launchers || p == "com.android.systemui" ||
            p.startsWith("com.android.launcher") || p == "com.miui.home"

        val open = HashMap<String, Long>()
        val sessions = ArrayList<Triple<String, Long, Long>>()
        val e = UsageEvents.Event()
        while (events.hasNextEvent()) {
            events.getNextEvent(e)
            val p = e.packageName ?: continue
            if (skip(p)) continue
            when (e.eventType) {
                UsageEvents.Event.ACTIVITY_RESUMED -> {
                    // A different app coming forward closes any other open session.
                    for ((q, start) in open.entries.toList()) {
                        if (q != p) { sessions.add(Triple(q, start, e.timeStamp)); open.remove(q) }
                    }
                    open.putIfAbsent(p, e.timeStamp)
                }
                UsageEvents.Event.ACTIVITY_PAUSED, UsageEvents.Event.ACTIVITY_STOPPED -> {
                    val start = open.remove(p)
                    if (start != null) sessions.add(Triple(p, start, e.timeStamp))
                }
                UsageEvents.Event.SCREEN_NON_INTERACTIVE -> {
                    for ((q, start) in open) sessions.add(Triple(q, start, e.timeStamp))
                    open.clear()
                }
            }
        }
        sessions.sortBy { it.second }

        // Merge sessions of the same app separated by less than 2 minutes.
        val merged = ArrayList<Triple<String, Long, Long>>()
        val lastIdx = HashMap<String, Int>()
        for (s in sessions) {
            val i = lastIdx[s.first]
            if (i != null && s.second - merged[i].third < 2 * 60_000L) {
                merged[i] = Triple(s.first, merged[i].second, maxOf(merged[i].third, s.third))
            } else {
                merged.add(s)
                lastIdx[s.first] = merged.size - 1
            }
        }

        val labels = HashMap<String, String>()
        fun label(p: String) = labels.getOrPut(p) {
            try {
                packageManager.getApplicationLabel(packageManager.getApplicationInfo(p, 0)).toString()
            } catch (ignored: Exception) {
                val generic = setOf("com", "org", "net", "in", "android", "app", "apps", "mobile", "google", "client")
                (p.split('.').firstOrNull { it !in generic } ?: p.substringAfterLast('.')).replaceFirstChar { it.uppercase() }
            }
        }
        return merged
            .filter { it.third - it.second >= 60_000L }
            .sortedBy { it.second }
            .map { mapOf("package" to it.first, "app" to label(it.first), "begin" to it.second, "end" to it.third) }
    }

    private fun metaString(name: String): String = try {
        val info = packageManager.getApplicationInfo(packageName, PackageManager.GET_META_DATA)
        info.metaData?.getString(name) ?: ""
    } catch (e: Exception) {
        ""
    }

    private fun mapsKey(): String = try {
        val info = packageManager.getApplicationInfo(packageName, PackageManager.GET_META_DATA)
        info.metaData?.getString("com.google.android.geo.API_KEY") ?: ""
    } catch (e: Exception) {
        ""
    }

    private fun events(call: MethodCall, result: MethodChannel.Result) {
        val from = (call.argument<Number>("from") ?: 0).toLong()
        val to = (call.argument<Number>("to") ?: System.currentTimeMillis()).toLong()
        val uri = CalendarContract.Instances.CONTENT_URI.buildUpon().also {
            ContentUris.appendId(it, from)
            ContentUris.appendId(it, to)
        }.build()
        val cols = arrayOf(
            CalendarContract.Instances.EVENT_ID,
            CalendarContract.Instances.TITLE,
            CalendarContract.Instances.BEGIN,
            CalendarContract.Instances.END,
            CalendarContract.Instances.EVENT_LOCATION,
            CalendarContract.Instances.ALL_DAY,
            CalendarContract.Instances.CALENDAR_DISPLAY_NAME,
            CalendarContract.Instances.STATUS,
        )
        val out = ArrayList<Map<String, Any?>>()
        try {
            contentResolver.query(uri, cols, null, null, "${CalendarContract.Instances.BEGIN} ASC")?.use { c ->
                while (c.moveToNext()) {
                    if (c.getInt(7) == CalendarContract.Instances.STATUS_CANCELED) continue
                    out.add(mapOf(
                        "id" to c.getLong(0).toString() + "-" + c.getLong(2),
                        "title" to c.getString(1),
                        "begin" to c.getLong(2),
                        "end" to c.getLong(3),
                        "location" to c.getString(4),
                        "allDay" to (c.getInt(5) == 1),
                        "calendar" to c.getString(6),
                    ))
                }
            }
            result.success(out)
        } catch (e: Exception) {
            result.error("read", e.message, null)
        }
    }

    /**
     * Inbox and sent texts between from and to, newest first, capped at 3000.
     * Read off the main thread; message bodies are never logged.
     */
    private fun sms(call: MethodCall, result: MethodChannel.Result) {
        val from = (call.argument<Number>("from") ?: 0).toLong()
        val to = (call.argument<Number>("to") ?: System.currentTimeMillis()).toLong()
        Thread {
            val out = ArrayList<Map<String, Any?>>()
            try {
                val cols = arrayOf(Telephony.Sms._ID, Telephony.Sms.ADDRESS, Telephony.Sms.BODY, Telephony.Sms.DATE, Telephony.Sms.TYPE)
                val where = "${Telephony.Sms.DATE} >= ? AND ${Telephony.Sms.DATE} <= ? AND ${Telephony.Sms.TYPE} IN (" +
                    "${Telephony.Sms.MESSAGE_TYPE_INBOX}, ${Telephony.Sms.MESSAGE_TYPE_SENT})"
                contentResolver.query(Telephony.Sms.CONTENT_URI, cols, where, arrayOf(from.toString(), to.toString()),
                    "${Telephony.Sms.DATE} DESC")?.use { c ->
                    while (c.moveToNext() && out.size < 3000) {
                        out.add(mapOf(
                            "id" to c.getLong(0).toString(),
                            "address" to c.getString(1),
                            "body" to c.getString(2),
                            "date" to c.getLong(3),
                            "type" to c.getInt(4),
                        ))
                    }
                }
                runOnUiThread { result.success(out) }
            } catch (e: Exception) {
                runOnUiThread { result.error("read", e.javaClass.simpleName, null) }
            }
        }.start()
    }
}
