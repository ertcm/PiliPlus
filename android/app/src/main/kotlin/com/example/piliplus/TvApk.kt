package com.example.piliplus

import android.content.ContentValues
import android.os.Environment
import android.provider.MediaStore
import java.security.DigestInputStream
import android.net.Uri
import androidx.core.content.FileProvider

import android.content.Context
import android.content.pm.PackageInfo
import android.content.pm.PackageManager
import android.os.Build
import java.io.File
import java.security.MessageDigest

@Suppress("DEPRECATION")
internal fun inspectTvApk(activity: Context, file: File, digest: String? = null): Map<String,Any> {
    require(file.isFile && file.length() in 1..536870912L) {"安装包不存在或过大"}
    val pm=activity.packageManager
    val flags=if(Build.VERSION.SDK_INT>=28) PackageManager.GET_SIGNING_CERTIFICATES else PackageManager.GET_SIGNATURES
    val app=pm.getPackageInfo(activity.packageName,flags)
    val apk=pm.getPackageArchiveInfo(file.absolutePath,flags) ?: error("无法读取 APK")
    fun signers(info:PackageInfo) = if(Build.VERSION.SDK_INT>=28)
        info.signingInfo?.apkContentsSigners?.toSet() else info.signatures?.toSet()
    fun code(info:PackageInfo) = if(Build.VERSION.SDK_INT>=28) info.longVersionCode else info.versionCode.toLong()
    require(apk.packageName==app.packageName) {"此安装包不属于本电视版"}
    require(!signers(app).isNullOrEmpty() && signers(apk)==signers(app)) {"签名不一致，已停止更新"}
    java.util.zip.ZipFile(file).use { zip ->
        val intel = Build.SUPPORTED_ABIS.firstOrNull()?.startsWith("x86") == true
        require(Build.SUPPORTED_ABIS.any { abi ->
            if (intel && !abi.startsWith("x86")) return@any false
            zip.getEntry("lib/$abi/libapp.so") != null && zip.getEntry("lib/$abi/libflutter.so") != null
        }) { "安装包与当前系统架构不兼容" }
    }
    require(code(apk)>code(app)) {"安装包没有比当前版本更新"}
    require((apk.applicationInfo?.minSdkVersion ?: 24)<=Build.VERSION.SDK_INT) {"此版本需要更高版本的 Android"}
    return mapOf("code" to code(apk), "version" to (apk.versionName ?: ""),
        "sha256" to (digest ?: tvApkDigest(file)))
}

@Suppress("DEPRECATION")
internal fun exportTvApk(context: Context, file: File): String {
    val info = inspectTvApk(context, file)
    val version = info["version"].toString().replace(Regex("[^0-9A-Za-z.-]"), "_").take(48)
    val dir = Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS)
    val name = "PiliPlus-TV-$version-${System.currentTimeMillis()}.apk"
    val dest = File(dir, name)
    val publicUri: Uri
    fun copyVerified(out: java.io.OutputStream) {
        val digest = MessageDigest.getInstance("SHA-256")
        out.use { sink ->
            DigestInputStream(file.inputStream(), digest).use { it.copyTo(sink, 65536) }
        }
        check(digest.digest().joinToString("") { "%02x".format(it) } == info["sha256"]) {
            "安装包已更改，请重新检查"
        }
    }
    if (Build.VERSION.SDK_INT >= 29) {
        val resolver = context.contentResolver
        val values = ContentValues().apply {
            put(MediaStore.MediaColumns.DISPLAY_NAME, name)
            put(MediaStore.MediaColumns.MIME_TYPE, "application/vnd.android.package-archive")
            put(MediaStore.MediaColumns.RELATIVE_PATH, Environment.DIRECTORY_DOWNLOADS)
            put(MediaStore.MediaColumns.IS_PENDING, 1)
        }
        val uri = checkNotNull(resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values))
        publicUri = uri
        try {
            copyVerified(checkNotNull(resolver.openOutputStream(uri)))
            values.clear()
            values.put(MediaStore.MediaColumns.IS_PENDING, 0)
            check(resolver.update(uri, values, null, null) == 1)
        } catch (e: Exception) {
            resolver.delete(uri, null, null)
            throw e
        }
    } else {
        publicUri = FileProvider.getUriForFile(context, context.packageName + ".tvupdates", dest)
        check(dir.isDirectory || dir.mkdirs())
        val temp = File.createTempFile(".tv-", ".part", dir)
        try {
            copyVerified(temp.outputStream())
            check(temp.renameTo(dest))
        } finally {
            temp.delete()
        }
    }
    context.getSharedPreferences("tv-public-update", Context.MODE_PRIVATE).edit()
        .putString("sha", info["sha256"] as String)
        .putString("uri", publicUri.toString())
        .putString("path", dest.absolutePath).apply()
    return dest.absolutePath
}

// Only use the public copy if it still matches the verified private package.
internal fun publicTvApk(context: Context, sha: String): Pair<String, Uri>? = runCatching {
    val prefs = context.getSharedPreferences("tv-public-update", Context.MODE_PRIVATE)
    if (prefs.getString("sha", null) != sha) return null
    val uri = Uri.parse(prefs.getString("uri", null) ?: return null)
    val path = prefs.getString("path", null) ?: return null
    val digest = MessageDigest.getInstance("SHA-256")
    context.contentResolver.openInputStream(uri)?.use { input ->
        val buf = ByteArray(65536)
        while (true) {
            val n = input.read(buf)
            if (n < 0) break
            digest.update(buf, 0, n)
        }
    } ?: return null
    if (digest.digest().joinToString("") { "%02x".format(it) } != sha) return null
    path to uri
}.getOrNull()

internal fun tvApkDigest(file: File): String {
    val sha = MessageDigest.getInstance("SHA-256")
    file.inputStream().buffered().use { stream ->
        val buf = ByteArray(65536)
        while (true) {
            val n = stream.read(buf)
            if (n <= 0) break
            sha.update(buf, 0, n)
        }
    }
    return sha.digest().joinToString("") { "%02x".format(it) }
}
