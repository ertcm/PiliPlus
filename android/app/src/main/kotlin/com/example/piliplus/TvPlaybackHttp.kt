package com.example.piliplus

import okhttp3.ConnectionPool
import okhttp3.Dns
import okhttp3.OkHttpClient
import java.net.Inet4Address
import java.net.InetSocketAddress
import java.net.Proxy
import java.net.UnknownHostException
import java.util.concurrent.TimeUnit

/** One route and bounded idle pool per media bridge. A quality or episode
 * switch does not need a fresh connection pool or new DNS policy. */
internal class TvPlaybackHttp {
    private data class Route(val ipv4: Boolean, val host: String?, val port: Int?)
    private var active: Route? = null
    private var client: OkHttpClient? = null

    @Synchronized
    fun get(ipv4: Boolean, host: String?, port: Int?): OkHttpClient {
        val route = Route(ipv4, host, port)
        if (route == active) client?.let { return it }
        val builder = OkHttpClient.Builder().connectionPool(ConnectionPool(5, 30, TimeUnit.SECONDS))
        if (ipv4) {
            builder.dns(object : Dns {
                override fun lookup(hostname: String) =
                    Dns.SYSTEM.lookup(hostname).filterIsInstance<Inet4Address>()
                        .ifEmpty { throw UnknownHostException("No IPv4 address") }
            })
        }
        if (host != null || port != null) {
            require(!host.isNullOrBlank() && port != null && port in 1..65535)
            // OkHttp resolves the proxy at connection time, off the UI thread.
            builder.proxy(Proxy(Proxy.Type.HTTP, InetSocketAddress.createUnresolved(host, port)))
        }
        val next = builder.build()
        close()
        active = route
        client = next
        return next
    }

    @Synchronized
    fun close() {
        client?.run {
            dispatcher.cancelAll()
            connectionPool.evictAll()
        }
        client = null
        active = null
    }
}
