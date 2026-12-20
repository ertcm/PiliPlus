package com.example.piliplus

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
    require(code(apk)>code(app)) {"安装包没有比当前版本更新"}
    require((apk.applicationInfo?.minSdkVersion ?: 24)<=Build.VERSION.SDK_INT) {"此版本需要更高版本的 Android"}
    return mapOf("code" to code(apk), "version" to (apk.versionName ?: ""),
        "sha256" to (digest ?: tvApkDigest(file)))
}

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
