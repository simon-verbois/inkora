package dev.inkora.inkora

import android.content.ClipData
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.content.FileProvider
import java.io.File

/**
 * Hands an APK that the app downloaded itself to the system package installer.
 * Only the GitHub build declares the install permission and the file provider
 * (src/githubUpdates), so this is unreachable in any other build.
 */
object AppUpdateInstaller {
    /** Returns "started", or "permission" when the user must first allow installs from Inkora. */
    fun install(context: Context, path: String): String {
        val folder = File(context.cacheDir, "updates").canonicalFile
        val file = File(path).canonicalFile
        require(file.parentFile == folder && file.name.endsWith(".apk") && file.isFile) {
            "The update must be a downloaded APK."
        }
        // A development build (another package) must never replace the installed app.
        @Suppress("DEPRECATION")
        val archive = context.packageManager.getPackageArchiveInfo(file.path, 0)
        require(archive?.packageName == context.packageName) {
            "The update is not an Inkora package."
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && !context.packageManager.canRequestPackageInstalls()) {
            // The system settings screen comes back to the app once the user has chosen.
            context.startActivity(
                Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:${context.packageName}"))
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
            )
            return "permission"
        }
        val uri = FileProvider.getUriForFile(context, "${context.packageName}.updates", file)
        context.startActivity(
            Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(uri, "application/vnd.android.package-archive")
                clipData = ClipData.newRawUri(file.name, uri)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
            },
        )
        return "started"
    }
}
