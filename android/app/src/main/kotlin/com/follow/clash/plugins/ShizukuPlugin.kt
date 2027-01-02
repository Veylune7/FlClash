package com.follow.clash.plugins

import android.content.Context
import com.follow.clash.common.Components
import com.follow.clash.shizuku.ShizukuKeepAliveManager
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch

class ShizukuPlugin : FlutterPlugin, MethodChannel.MethodCallHandler {

    private lateinit var context: Context
    private var channel: MethodChannel? = null
    private lateinit var scope: CoroutineScope

    private val statusListener: () -> Unit = {
        if (::scope.isInitialized) {
            scope.launch {
                val ch = channel ?: return@launch
                val env = try {
                    ShizukuKeepAliveManager.getEnvironment(context)
                } catch (e: CancellationException) {
                    throw e
                } catch (_: Throwable) {
                    return@launch
                }
                runCatching { ch.invokeMethod("statusChanged", env) }
            }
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
                scope.launch {
                    try {
                        result.success(ShizukuKeepAliveManager.getEnvironment(context))
                    } catch (e: CancellationException) {
                        throw e
                    } catch (e: Throwable) {
                        result.error("SHIZUKU_ENV_ERROR", e.message, null)
                    }
                }
            }
            "requestPermission" -> {
                scope.launch {
                    try {
                        result.success(ShizukuKeepAliveManager.requestPermission(context))
                    } catch (e: CancellationException) {
                        throw e
                    } catch (e: Throwable) {
                        result.success(
                            mapOf(
                                "granted" to false,
                                "error" to (e.message ?: "请求 Shizuku 授权失败"),
                                "environment" to ShizukuKeepAliveManager.getEnvironment(context),
                            ),
                        )
                    }
                }
            }
            "queryKeepAliveStatus" -> {
                scope.launch {
                    try {
                        result.success(ShizukuKeepAliveManager.queryKeepAliveStatus(context))
                    } catch (e: CancellationException) {
                        throw e
                    } catch (e: Throwable) {
                        result.success(
                            mapOf(
                                "ok" to false,
                                "error" to (e.message ?: "查询保活状态失败"),
                                "items" to emptyList<Map<String, Any>>(),
                                "environment" to ShizukuKeepAliveManager.getEnvironment(context),
                            ),
                        )
                    }
                }
            }
            "applyKeepAlive" -> {
                scope.launch {
                    try {
                        result.success(ShizukuKeepAliveManager.applyKeepAlive(context))
                    } catch (e: CancellationException) {
                        throw e
                    } catch (e: Throwable) {
                        result.success(
                            mapOf(
                                "ok" to false,
                                "error" to (e.message ?: "执行一键保活失败"),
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
