package io.github.ccch1mneyyy.dsh_app.phone.background

import android.content.Context
import android.os.Bundle
import android.os.Process
import java.io.IOException

/**
 * Root mode service: wraps su availability and provides root command execution
 * for DSH sessions. Distinct from PRoot (which only fakes root inside the guest).
 *
 * Only real root (uid 0 via Magisk/KernelSU/APatch) is reported as available.
 */
class RootModeService(private val context: Context) {

    @Volatile
    private var rootForSessions: Boolean = false

    @Volatile
    private var cachedAvailable: Boolean? = null

    /** Check if real root (uid 0) is available via su. */
    fun isAvailable(): Boolean {
        cachedAvailable?.let { return it }
        val result = runCatching {
            val process = ProcessBuilder("su", "-c", "id -u").start()
            val output = process.inputStream.bufferedReader().readText().trim()
            val exitCode = process.waitFor()
            exitCode == 0 && output == "0"
        }.getOrDefault(false)
        cachedAvailable = result
        return result
    }

    /** Get the root backend name. */
    fun backend(): String = when {
        isAvailable() -> "su"
        else -> "none"
    }

    /** Execute a command as root via su. Returns stdout or null on failure. */
    fun executeAsRoot(command: String): String? {
        if (!isAvailable()) return null
        return runCatching {
            val process = ProcessBuilder("su", "-c", command).start()
            val stdout = process.inputStream.bufferedReader().readText()
            val stderr = process.errorStream.bufferedReader().readText()
            val exitCode = process.waitFor()
            if (exitCode == 0) stdout else null
        }.getOrNull()
    }

    /** Enable/disable root mode for sessions. */
    fun setRootForSessions(enabled: Boolean): Boolean {
        if (enabled && !isAvailable()) return false
        rootForSessions = enabled
        return true
    }

    /** Whether root mode is enabled for sessions. */
    fun rootForSessionsEnabled(): Boolean = rootForSessions

    /** Status map for the Flutter side. */
    fun status(): Map<String, Any?> = mapOf(
        "available" to isAvailable(),
        "backend" to backend(),
        "uid" to if (isAvailable()) 0 else Process.myUid(),
        "rootForSessions" to rootForSessions,
    )
}
