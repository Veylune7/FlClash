
-keep class com.follow.clash.models.** { *; }

-keep class com.follow.clash.service.models.** { *; }

# Gson serializes the observation and its run identity by field name.
-keep class com.follow.clash.ServiceStateMachine$Observation { *; }
-keep class com.follow.clash.common.RunId { *; }

-keep class com.follow.clash.shizuku.KeepAliveUserService { *; }
-keep class com.follow.clash.shizuku.IKeepAliveService { *; }
-keep class com.follow.clash.shizuku.IKeepAliveService$** { *; }
-keep class rikka.shizuku.** { *; }
-keep interface rikka.shizuku.** { *; }
-keep class moe.shizuku.** { *; }
-keep interface moe.shizuku.** { *; }
