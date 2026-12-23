package com.example.piliplus

import okhttp3.Call
import okhttp3.OkHttpClient
import okhttp3.Request
import java.io.File
import java.io.IOException
import java.io.RandomAccessFile
import java.util.concurrent.TimeUnit

/** Byte ranges always refer to the uncompressed, checksum-pinned APK. */
internal class TvApkTransfer(
    private val urls: List<String>,
    private val expected: Long,
    private val partial: File,
    private val progress: (Long, Long, Long, Int, String) -> Unit,
    private val client: Call.Factory = OkHttpClient.Builder()
        .connectTimeout(12, TimeUnit.SECONDS)
        .readTimeout(35, TimeUnit.SECONDS)
        .retryOnConnectionFailure(false)
        .followSslRedirects(false)
        .build()
) {
    companion object {
        const val LIMIT = 512L * 1024 * 1024
        private val range = Regex("""bytes (\d+)-(\d+)/(\d+)""")
    }

    @Volatile private var current: Call? = null
    @Volatile var paused = false
        private set

    fun pause() {
        paused = true
        current?.cancel()
    }

    private fun active() {
        if (paused || Thread.currentThread().isInterrupted) throw InterruptedException()
    }

    // A session can start at an existing offset, even after process death.
    // Only commit after verification. A bad mirror cannot poison later retries.
    fun run(verify: (File) -> Boolean) {
        require(expected in 0..LIMIT && urls.isNotEmpty())
        val attempts = maxOf(4, urls.size)
        for (attempt in 0 until attempts) {
            active()
            val index = attempt % urls.size
            try {
                if (partial.length() > (if (expected > 0) expected else LIMIT)) partial.delete()
                // When an older manifest omits size, an interrupted final
                // verification can still leave a complete signed file.
                if (expected == 0L && partial.length() > 0 && verify(partial)) {
                    active()
                    return
                }
                if (expected == 0L || partial.length() != expected) {
                    var parts = 0
                    while (!fetch(index)) {
                        active()
                        if (++parts >= 512) throw IOException("too many ranges")
                    }
                }
                active()
                progress(partial.length(), partial.length(), 0, index, "正在校验安装包")
                if (verify(partial)) {
                    active()
                    return
                }
                check(partial.delete()) { "无法清理校验失败的文件" }
                throw IOException("checksum")
            } catch (e: IOException) {
                active()
                if (attempt == attempts - 1) throw IOException(if (e.message == "checksum")
                    "安装包校验失败，请更换下载源" else "下载失败，请检查网络、存储空间或更换下载源", e)
                val delay = 1L shl minOf(attempt, 2)
                val next = (attempt + 1) % urls.size
                progress(partial.length(), expected, 0, next,
                    "$delay 秒后${if (index != next) "切换下载源并" else ""}重试（${attempt + 1}/${attempts - 1}）")
                repeat((delay * 10).toInt()) {
                    active()
                    Thread.sleep(100)
                }
            } finally {
                current = null
            }
        }
    }

    // A CDN can cap the size of each 206 response. Append only contiguous,
    // correctly bounded chunks and ask the same server for the next range.
    private fun fetch(index: Int): Boolean {
        active()
        val offset = partial.length()
        val request = Request.Builder().url(urls[index]).header("Accept-Encoding", "identity")
        val url = request.build().url
        require(url.isHttps)
        if (url.host == "api.github.com" && url.encodedPath.startsWith("/repos/ertcm/PiliPlus/contents/")) {
            request.header("Accept", "application/vnd.github.raw+json")
        }
        if (offset > 0) request.header("Range", "bytes=$offset-")
        progress(offset, expected, 0, index, if (offset > 0) "正在续传" else "正在连接")
        val call = client.newCall(request.build())
        current = call
        active()
        call.execute().use { response ->
            val body = response.body ?: throw IOException("no body")
            if (response.header("Content-Encoding", "identity")?.lowercase() != "identity") {
                throw IOException("encoding")
            }
            val resumed = response.code == 206
            if (response.code == 416 && offset > 0) {
                partial.delete()
                throw IOException("range unavailable")
            }
            if (!resumed && response.code != 200) throw IOException("HTTP ${response.code}")
            val length = body.contentLength()
            var partEnd = 0L
            val total = if (resumed) {
                val values = range.matchEntire(response.header("Content-Range") ?: "")?.groupValues
                val start = values?.get(1)?.toLongOrNull()
                val end = values?.get(2)?.toLongOrNull()
                val size = values?.get(3)?.toLongOrNull()
                if (start != offset || end == null || size == null || size <= offset ||
                    end < offset || end >= size || (length >= 0 && length != end + 1 - offset)) {
                    throw IOException("wrong range")
                }
                partEnd = end + 1
                size
            } else if (length >= 0) length else expected
            if (!resumed) partEnd = total
            if (total > LIMIT || (expected > 0 && expected != total)) throw IOException("size")
            active()
            RandomAccessFile(partial, "rw").use { out ->
                // A 200 on a Range request means the server sent the whole file.
                if (!resumed) out.setLength(0)
                var written = if (resumed) offset else 0L
                out.seek(written)
                var mark = System.nanoTime()
                var previous = written
                var speed = 0L
                val buffer = ByteArray(65536)
                val stream = body.byteStream()
                progress(written, total, 0, index, "")
                while (true) {
                    active()
                    val n = stream.read(buffer)
                    if (n < 0) break
                    if (written + n > LIMIT || (partEnd > 0 && written + n > partEnd)) {
                        throw IOException("too large")
                    }
                    out.write(buffer, 0, n)
                    written += n
                    val now = System.nanoTime()
                    if (now - mark >= 650_000_000L || written == total) {
                        val sample = (written - previous) * 1_000_000_000L / (now - mark).coerceAtLeast(1)
                        speed = if (speed == 0L) sample else (speed * 2 + sample) / 3
                        previous = written
                        mark = now
                        progress(written, total, speed, index, "")
                    }
                }
                if (written == 0L || (partEnd > 0 && written != partEnd)) throw IOException("truncated")
                return total == 0L || written == total
            }
        }
    }
}
