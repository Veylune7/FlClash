package com.follow.clash

import com.follow.clash.models.SharedState

/** Quick Settings label: the running profile's name, otherwise the app name. */
internal fun tileLabel(
    look: TileLook,
    profileName: String,
    appName: String,
): String {
    if (look != TileLook.RUNNING) return appName
    val name = profileName.trim()
    return if (name.isEmpty() || name == SharedState().currentProfileName) appName else name
}
