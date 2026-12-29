package com.follow.clash.plugins

import android.content.Context
import android.os.Handler
import android.os.Looper
import com.follow.clash.common.Components
import com.follow.clash.shizuku.ShizukuKeepAliveManager
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch

class ShizukuPlugin : FlutterPlugin, MethodChannel.MethodCallHandler {

    private lateinit var context: Context
    private var channel: MethodChannel? = null
    private lateinit var scope: CoroutineScope
    private val mainHandler = Handler(Looper.getMainLooper())

    private val statusListener: () -> Unit = {
        mainHandler.post {
            val ch = channel ?: return@post
            val env = runCatching {
                ShizukuKeepAliveManager.getEnvironment(context)
            }.getOrNull() ?: return@post
            runCatching { ch.invokeMethod("statusChanged", env) }
        }
    }

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
        channel = MethodChannel(binding.binaryMessenger, "${Components.PACKAGE_NAME}/shizuku").apply {
            setMethodCallHandler(this@ShizukuPlugin)
        }
        ShizukuKeepAliveManager.addStatusListener(statusListener)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        ShizukuKeepAliveManager.removeStatusListener(statusListener)
        channel?.setMethodCallHandler(null)
        channel = null
        if (::scope.isInitialized) {
            scope.cancel()
        }
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "getEnvironment" -> {
                result.success(ShizukuKeepAliveManager.getEnvironment(context))
            }
            "requestPermission" -> {
                scope.launch {
                    runCatching { ShizukuKeepAliveManager.requestPermission(context) }
                        .onSuccess { result.success(it) }
                        .onFailure {
                            result.success(
                                mapOf(
                                    "granted" to false,
                                    "error" to (it.message ?: "请求 Shizuku 授权失败"),
                                    "environment" to ShizukuKeepAliveManager.getEnvironment(context),
                                ),
                            )
                        }
                }
            }
            "queryKeepAliveStatus" -> {
                scope.launch {
                    runCatching { ShizukuKeepAliveManager.queryKeepAliveStatus(context) }
                        .onSuccess { result.success(it) }
                        .onFailure {
                            result.success(
                                mapOf(
                                    "ok" to false,
                                    "error" to (it.message ?: "查询保活状态失败"),
                                    "items" to emptyList<Map<String, Any>>(),
                                    "environment" to ShizukuKeepAliveManager.getEnvironment(context),
                                ),
                            )
                        }
                }
            }
            "applyKeepAlive" -> {
                scope.launch {
                    runCatching { ShizukuKeepAliveManager.applyKeepAlive(context) }
                        .onSuccess { result.success(it) }
                        .onFailure {
                            result.success(
                                mapOf(
                                    "ok" to false,
                                    "error" to (it.message ?: "执行一键保活失败"),
                                    "items" to emptyList<Map<String, Any>>(),
                                    "environment" to ShizukuKeepAliveManager.getEnvironment(context),
                                ),
                            )
                        }
                }
            }
            "openVpnSettings" -> {
                result.success(ShizukuKeepAliveManager.openVpnSettings(context))
            }
            "openOriginOsPowerSettings" -> {
                result.success(ShizukuKeepAliveManager.openOriginOsPowerSettings(context))
            }
            "openOriginOsAutoStartSettings" -> {
                result.success(ShizukuKeepAliveManager.openOriginOsAutoStartSettings(context))
            }
            "openBatteryOptimizationDialog" -> {
                result.success(ShizukuKeepAliveManager.openBatteryOptimizationDialog(context))
            }
            "openAppDetails" -> {
                result.success(ShizukuKeepAliveManager.openAppDetails(context))
            }
            else -> result.notImplemented()
        }
    }
}
