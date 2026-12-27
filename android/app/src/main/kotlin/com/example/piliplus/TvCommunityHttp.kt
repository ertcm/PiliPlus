package com.example.piliplus

import okhttp3.Call
import okhttp3.Connection
import okhttp3.ConnectionPool
import okhttp3.Dns
import okhttp3.EventListener
import okhttp3.Handshake
import okhttp3.HttpUrl.Companion.toHttpUrl
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import java.io.IOException
import java.io.InterruptedIOException
import java.net.Inet4Address
import java.net.Inet6Address
import java.net.InetAddress
import java.net.InetSocketAddress
import java.net.Proxy
import java.net.UnknownHostException
import java.util.concurrent.TimeUnit
import java.util.concurrent.FutureTask
import java.util.concurrent.TimeoutException
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicReference
import javax.net.ssl.SSLException

/** Direct community traffic. Uses the platform TLS implementation and system trust.
 * No app cookies, Bilibili interceptors, redirects, or automatic write retries. */
internal class TvCommunityHttp {
    private val closed = AtomicBoolean()
    private val client = OkHttpClient.Builder()
        .proxy(Proxy.NO_PROXY)
        .dns(object : Dns {
            override fun lookup(hostname: String): List<InetAddress> =
                Dns.SYSTEM.lookup(hostname).filterIsInstance<Inet4Address>()
                    .ifEmpty { throw UnknownHostException("No IPv4 address") }
        })
        .connectionPool(ConnectionPool(3, 45, TimeUnit.SECONDS))
        .connectTimeout(12, TimeUnit.SECONDS)
        // OkHttp applies the socket read timeout during TLS negotiation.
        .readTimeout(18, TimeUnit.SECONDS)
        .writeTimeout(12, TimeUnit.SECONDS)
        .callTimeout(35, TimeUnit.SECONDS)
        .followRedirects(false)
        .followSslRedirects(false)
        .retryOnConnectionFailure(false)
        .eventListenerFactory { it.request().tag(Trace::class.java) ?: EventListener.NONE }
        .addNetworkInterceptor { chain ->
            val trace = checkNotNull(chain.request().tag(Trace::class.java))
            // Runs after authenticated TLS, before the first HTTP header.
            // Both families and HTTP follow-ups must pass the same gate.
            if (!trace.winner.compareAndSet(null, trace)) throw IOException("Already sent")
            trace.other?.cancel()
            trace.advance("HTTP")
            chain.proceed(chain.request())
        }
        .build()

    private val ipv6 = client.newBuilder()
        .connectionPool(ConnectionPool(3, 45, TimeUnit.SECONDS))
        .dns(object : Dns {
            override fun lookup(hostname: String): List<InetAddress> =
                Dns.SYSTEM.lookup(hostname).filterIsInstance<Inet6Address>()
                    .ifEmpty { throw UnknownHostException("No IPv6 address") }
        }).build()

    private class Trace(val family: String, val winner: AtomicReference<Trace?>) : EventListener() {
        var other: Call? = null
        private var reused = true
        private var protocol = ""
        private val times = mutableListOf<String>()
        private var started = System.nanoTime()
        private var phase = "准备"
        fun advance(next: String) {
            val now = System.nanoTime()
            if (phase != "准备") times += "$phase ${(now - started) / 1_000_000}ms"
            phase = next
            started = now
        }
        override fun dnsStart(call: Call, domainName: String) = advance("DNS")
        override fun connectStart(call: Call, inetSocketAddress: InetSocketAddress, proxy: Proxy) {
            reused = false
            advance("TCP")
        }
        override fun connectionAcquired(call: Call, connection: Connection) {
            protocol = connection.protocol().toString()
        }
        override fun secureConnectStart(call: Call) = advance("TLS")
        override fun secureConnectEnd(call: Call, handshake: Handshake?) = advance("协商")
        fun report(error: IOException? = null): String {
            val failure = when (error) {
                null -> ""
                is InterruptedIOException -> "$phase 超时"
                is SSLException -> "TLS 校验或握手失败"
                else -> "$phase 失败"
            }
            advance("完成")
            val route = if (protocol.isEmpty()) family
                else "$family $protocol " + if (reused) "复用" else "新建"
            return listOf(route, failure, times.joinToString("  ")).filter { it.isNotEmpty() }.joinToString(" · ")
        }
    }

    @JvmOverloads
    fun execute(url: String, post: Boolean, body: String?, version: String, probe: Boolean,
                preferV6: Boolean = false): Map<String, Any> {
        val uri = url.toHttpUrl()
        require(uri.isHttps && uri.host == "bsb.prts.cc" && uri.port == 443 &&
            uri.username.isEmpty() && uri.password.isEmpty() && uri.fragment == null)
        val path = uri.encodedPath
        require(path in if (post) setOf("/api/skipSegments", "/api/voteOnSponsorTime",
            "/api/portVideo", "/api/viewedVideoSponsorTime") else setOf("/api/skipSegments",
            "/api/userInfo", "/api/status/uptime", "/api/portVideo"))
        require(!probe || (!post && path == "/api/status/uptime" && uri.query == null))
        val request = Request.Builder().url(uri)
            .header("Origin", "PiliPlus").header("X-Ext-Version", version)
        if (post) request.post(body?.toRequestBody("application/json; charset=utf-8".toMediaType())
            ?: ByteArray(0).toRequestBody())
        if (closed.get()) return mapOf("trace" to "已关闭")
        val winner = AtomicReference<Trace?>()
        val base = request.build()
        fun call(pool: OkHttpClient, trace: Trace): Call {
            val active = if (probe) pool.newBuilder()
                .connectionPool(ConnectionPool(0, 1, TimeUnit.SECONDS)).build() else pool
            return active.newCall(base.newBuilder().tag(Trace::class.java, trace).build())
        }
        val v4 = Trace("IPv4", winner)
        if (!preferV6) return run(call(client, v4), v4)
        val v6 = Trace("IPv6", winner)
        val first = call(ipv6, v6)
        if (probe) return run(first, v6)
        val second = call(client, v4)
        v4.other = first
        v6.other = second
        val primary = FutureTask { run(first, v6) }
        client.dispatcher.executorService.execute(primary)
        try {
            val early = try { primary.get(250, TimeUnit.MILLISECONDS) } catch (_: TimeoutException) { null }
            if (winner.get() === v6) return early ?: primary.get()
            val alternative = run(second, v4)
            if (winner.get() === v4) return alternative
            val preferred = early ?: primary.get()
            if (winner.get() === v6) return preferred
            return mapOf("trace" to "${preferred["trace"]}\n${alternative["trace"]}",
                "unsent" to !closed.get())
        } finally {
            first.cancel()
            second.cancel()
        }
    }

    private fun run(call: Call, trace: Trace): Map<String, Any> {
        return try {
            call.execute().use { response ->
                val source = response.body?.source() ?: throw IOException("No response")
                if (source.request(2_097_153)) throw IOException("Response too large")
                val text = source.readUtf8()
                mapOf("status" to response.code, "body" to text, "trace" to trace.report())
            }
        } catch (error: IOException) {
            mapOf("trace" to trace.report(error), "unsent" to (!closed.get() && trace.winner.get() == null))
        }
    }

    fun close() {
        closed.set(true)
        client.dispatcher.cancelAll()
        client.connectionPool.evictAll()
        ipv6.connectionPool.evictAll()
    }
}
