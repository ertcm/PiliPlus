package com.example.piliplus

import android.content.Context
import android.net.ConnectivityManager
import android.net.Uri
import android.os.SystemClock
import android.util.Log
import androidx.media3.common.C
import androidx.media3.database.StandaloneDatabaseProvider
import androidx.media3.datasource.DataSource
import androidx.media3.datasource.DataSpec
import androidx.media3.datasource.TransferListener
import androidx.media3.datasource.cache.CacheDataSource
import androidx.media3.datasource.cache.LeastRecentlyUsedCacheEvictor
import androidx.media3.datasource.cache.SimpleCache
import okhttp3.OkHttpClient
import okhttp3.Request
import java.io.File
import java.io.IOException
import java.io.InterruptedIOException
import java.security.MessageDigest
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicLong

/** State is scoped to a network. Hosts and timings only, never signed URLs. */
internal object TvRoutes {
    private data class Sample(var ms: Long = 450, var rate: Long = 0, var errors: Int = 0, var last: Long = 0)
    private val hosts = linkedMapOf<String, Sample>()
    private var network = ""
    private val warmed = mutableMapOf<String, Long>()
    val io = Executors.newFixedThreadPool(2)

    @Synchronized fun clear() { hosts.clear(); warmed.clear() }

    @Synchronized fun network(context: Context, proxy: String) {
        val id = runCatching {
            context.getSystemService(ConnectivityManager::class.java)?.activeNetwork.toString()
        }.getOrDefault("unknown") + proxy
        if (id != network) { clear(); network = id }
    }

    @Synchronized fun record(host: String, ms: Long, rate: Long, failed: Boolean) {
        if (host.isEmpty()) return
        if (hosts.size >= 48 && host !in hosts) hosts.remove(hosts.keys.first())
        val s = hosts.getOrPut(host) { Sample() }
        s.last = SystemClock.elapsedRealtime()
        if (failed) s.errors = (s.errors + 1).coerceAtMost(5)
        else {
            s.errors = (s.errors - 1).coerceAtLeast(0)
            if (ms > 0) s.ms = (s.ms + 3 * ms) / 4
            if (rate > 0) s.rate = rate
        }
    }

    @Synchronized fun order(urls: List<String>, smart: Boolean, bitrate: Long): List<String> {
        if (!smart) return urls
        val now = SystemClock.elapsedRealtime()
        return urls.sortedBy {
            val host = Uri.parse(it).host.orEmpty()
            val sample = hosts[host]?.takeIf { now - it.last < 600000 } ?: Sample()
            sample.ms + 3000 * sample.errors +
                (if (host.contains("mcdn")) 1400 else if (!host.endsWith(".bilivideo.com")) 650 else 0) +
                (if (sample.rate > 0 && sample.rate * 8 < bitrate) 1200 else 0)
        }
    }

    @Synchronized fun warm(client: OkHttpClient, urls: List<String>) {
        val now = SystemClock.elapsedRealtime()
        warmed.entries.removeAll { now - it.value > 30000 }
        urls.mapNotNull { Uri.parse(it).host }.distinct().take(3).forEach { host ->
            if (!host.endsWith(".bilivideo.com") || host in warmed || warmed.size >= 12) return@forEach
            warmed[host] = now
            io.execute {
                runCatching {
                    val request = Request.Builder().url("https://$host/").head().build()
                    client.newBuilder().followRedirects(false).callTimeout(1800, TimeUnit.MILLISECONDS)
                        .build().newCall(request).execute().close()
                }
            }
        }
    }
}

/** One process-wide LRU. Creation, eviction and removal run off the main thread.
 * Leave existing readers alone on a capacity change or a user-initiated clear. */
internal object TvVodCache {
    private var cache: SimpleCache? = null
    private var limit = 0
    private var users = 0
    private var clearing = false
    private fun directory(ctx: Context) = File(ctx.cacheDir, "tv-vod-v1")
    @Synchronized fun acquire(ctx: Context, mb: Int): SimpleCache? {
        if (mb <= 0 || clearing) return null
        if (limit != mb && users == 0) {
            cache?.release()
            cache = null
        }
        val storage = cache ?: SimpleCache(directory(ctx),
            LeastRecentlyUsedCacheEvictor(mb.coerceIn(32,4096) * 1048576L),
            StandaloneDatabaseProvider(ctx.applicationContext)).also { cache = it; limit = mb }
        users++
        return storage
    }
    @Synchronized fun release() {
        users--
        if (clearing && users == 0) clear(null)
    }
    @Synchronized fun clear(ctx: Context?): Boolean {
        if (users != 0) { clearing = true; return false }
        try {
            val storage = cache
            if (storage != null) storage.keys.toList().forEach { storage.removeResource(it) }
            else if (ctx != null && directory(ctx).exists()) {
                SimpleCache.delete(directory(ctx), StandaloneDatabaseProvider(ctx.applicationContext))
            }
            return true
        } finally { clearing = false }
    }
    @Synchronized fun size(ctx: Context): Long = cache?.cacheSpace ?:
        directory(ctx).walkTopDown().filter { it.isFile }.sumOf { it.length() }
}

internal class TvTrack(val label: String) {
    @Volatile var host = ""
    @Volatile var switches = 0
    @Volatile var firstByte = -1L
    @Volatile var error = ""
    @Volatile var speed = 0L
    val bytes = AtomicLong()
    val hits = AtomicLong()
    fun sample(elapsed: Long) { speed = bytes.getAndSet(0) * 1000 / elapsed }
}

/** A track contains only byte-identical mirrors of ONE representation.
 * DataSpec.subrange preserves Range, offsets, headers, flags and request key. */
internal class TvVodFactory(
    private val context: Context,
    private val network: DataSource.Factory,
    private val track: TvTrack,
    private val candidates: List<String>,
    private val cacheMb: Int,
    private val debug: Boolean,
    private val initial: DataSource.Factory = network
) : DataSource.Factory {
    @Volatile private var preferred = 0

    override fun createDataSource(): DataSource = object : DataSource {
        private val listeners = mutableListOf<TransferListener>()
        private var delegate: DataSource? = null
        private var cached = false
        override fun addTransferListener(listener: TransferListener) {
            listeners.add(listener)
            delegate?.addTransferListener(listener)
        }
        override fun getUri(): Uri? = delegate?.uri
        override fun getResponseHeaders(): Map<String, List<String>> = delegate?.responseHeaders.orEmpty()
        override fun open(spec: DataSpec): Long {
            val storage = runCatching { TvVodCache.acquire(context, cacheMb) }.getOrNull()
            cached = storage != null
            try {
                val source = if (storage == null) Routed() else CacheDataSource.Factory()
                    .setCache(storage)
                    .setFlags(CacheDataSource.FLAG_IGNORE_CACHE_ON_ERROR)
                    .setCacheKeyFactory {
                        // Full signed primary identifies this representation, including its session.
                        val hash = MessageDigest.getInstance("SHA-256").digest(spec.uri.toString().toByteArray())
                        android.util.Base64.encodeToString(hash, android.util.Base64.NO_WRAP)
                    }
                    .setUpstreamDataSourceFactory { Routed() }
                    .setEventListener(object : CacheDataSource.EventListener {
                        override fun onCachedBytesRead(cacheSizeBytes: Long, cachedBytesRead: Long) {
                            track.hits.addAndGet(cachedBytesRead)
                        }
                        override fun onCacheIgnored(reason: Int) {}
                    }).createDataSource()
                delegate = source
                listeners.forEach(source::addTransferListener)
                return source.open(spec)
            } catch (e: Exception) {
                close()
                throw e
            }
        }
        override fun read(buffer: ByteArray, offset: Int, length: Int) = checkNotNull(delegate).read(buffer, offset, length)
        override fun close() {
            try { delegate?.close() } finally {
                delegate = null
                if (cached) { cached = false; TvVodCache.release() }
            }
        }
    }

    private inner class Routed : DataSource {
        private val listeners = mutableListOf<TransferListener>()
        private var upstream: DataSource? = null
        private lateinit var original: DataSpec
        private var consumed = 0L
        private var expected = C.LENGTH_UNSET.toLong()
        private var index = 0
        private var tried = 0
        private var started = 0L
        private var base = 0L
        private var received = false
        override fun addTransferListener(listener: TransferListener) {
            listeners.add(listener)
            upstream?.addTransferListener(listener)
        }
        override fun getUri(): Uri? = upstream?.uri
        override fun getResponseHeaders(): Map<String, List<String>> = upstream?.responseHeaders.orEmpty()
        override fun open(spec: DataSpec): Long {
            original = spec
            consumed = 0
            expected = spec.length
            index = preferred
            tried = 0
            return connect()
        }
        private fun connect(): Long {
            while (true) {
                if (Thread.currentThread().isInterrupted) throw InterruptedIOException()
                val candidate = candidates[index]
                val spec = original.subrange(consumed).buildUpon().setUri(candidate).build()
                val source = if (tried == 0 && candidates.size > 1 && track.firstByte < 0)
                    initial.createDataSource() else network.createDataSource()
                upstream = source
                listeners.forEach(source::addTransferListener)
                track.host = spec.uri.host.orEmpty()
                started = SystemClock.elapsedRealtime()
                base = consumed
                received = false
                try {
                    val remaining = source.open(spec)
                    if (expected < 0 && remaining >= 0) expected = consumed + remaining
                    return remaining
                } catch (e: IOException) { advance(e) }
            }
        }
        private fun advance(e: IOException) {
            runCatching { upstream?.close() }
            upstream = null
            if (Thread.currentThread().isInterrupted ||
                (e is InterruptedIOException && e !is java.net.SocketTimeoutException)) throw e
            track.error = when (e) {
                is androidx.media3.datasource.HttpDataSource.InvalidResponseCodeException -> "HTTP ${e.responseCode}"
                is androidx.media3.datasource.HttpDataSource.HttpDataSourceException -> when {
                    e.cause is java.net.SocketTimeoutException -> "TIMEOUT"
                    e.type == androidx.media3.datasource.HttpDataSource.HttpDataSourceException.TYPE_OPEN -> "OPEN"
                    else -> "READ"
                }
                is java.io.EOFException -> "EOF"
                else -> "IO"
            }
            TvRoutes.record(track.host, 0, 0, true)
            if (debug) Log.i("PiliPlusFlow", "${track.label} ${track.host} ${track.error} offset=$consumed")
            if (++tried >= candidates.size) throw e
            index = (index + 1) % candidates.size
            track.switches++
        }
        override fun read(buffer: ByteArray, offset: Int, length: Int): Int {
            while (true) {
                try {
                    val n = checkNotNull(upstream).read(buffer, offset, length)
                    if (n == C.RESULT_END_OF_INPUT && consumed < expected) throw java.io.EOFException()
                    if (n > 0) {
                        if (!received) {
                            received = true
                            preferred = index
                            val ms = SystemClock.elapsedRealtime() - started
                            track.firstByte = ms
                            TvRoutes.record(track.host, ms, 0, false)
                            if (debug) Log.i("PiliPlusFlow", "${track.label} ${track.host} firstByteMs=$ms switches=${track.switches}")
                        }
                        consumed += n
                        track.bytes.addAndGet(n.toLong())
                    }
                    return n
                } catch (e: IOException) {
                    advance(e)
                    connect()
                }
            }
        }
        override fun close() {
            val elapsed = SystemClock.elapsedRealtime() - started
            if (received && elapsed > 500 && consumed - base > 65536) {
                TvRoutes.record(track.host, 0, (consumed - base) * 1000 / elapsed, false)
            }
            try { upstream?.close() } finally { upstream = null }
        }
    }
}
