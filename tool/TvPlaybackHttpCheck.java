// Use the same classpath as TvApkTransferCheck. This uses loopback only.
import com.example.piliplus.TvPlaybackHttp;
import java.io.*;
import java.net.*;
import java.nio.charset.StandardCharsets;
import java.util.concurrent.*;
import okhttp3.*;

class TvPlaybackHttpCheck {
    static void expect(boolean ok) {
        if (!ok) throw new AssertionError();
    }

    static CompletableFuture<String> respond(ServerSocket listener, String response) {
        return CompletableFuture.supplyAsync(() -> {
            try (Socket connection = listener.accept()) {
                connection.setSoTimeout(3500);
                var in = new BufferedReader(new InputStreamReader(
                    connection.getInputStream(), StandardCharsets.US_ASCII));
                String line = in.readLine();
                while (true) {
                    String header = in.readLine();
                    if (header == null || header.isEmpty()) break;
                }
                connection.getOutputStream().write(response.getBytes(StandardCharsets.US_ASCII));
                return line;
            } catch (IOException e) {
                throw new UncheckedIOException(e);
            }
        });
    }

    public static void main(String[] args) throws Exception {
        var pool = new TvPlaybackHttp();
        var direct = pool.get(false, null, null);
        expect(direct == pool.get(false, null, null));
        try (var listener = new ServerSocket(0, 4, InetAddress.getByName("127.0.0.1"))) {
            listener.setSoTimeout(4000);
            var client = pool.get(true, "127.0.0.1", listener.getLocalPort());
            expect(client != direct && client == pool.get(true, "127.0.0.1", listener.getLocalPort()));
            expect(client.proxy().type() == Proxy.Type.HTTP);
            var addresses = client.dns().lookup("localhost");
            expect(!addresses.isEmpty() && addresses.stream().allMatch(a -> a instanceof Inet4Address));
            var http = respond(listener,
                "HTTP/1.1 206 Partial Content\r\nContent-Length: 2\r\nConnection: close\r\n\r\nok");
            var request = new Request.Builder().url("http://media.example.invalid/video").build();
            try (var response = client.newCall(request).execute()) {
                expect(response.code() == 206 && response.body().string().equals("ok"));
            }
            expect(http.get(5, TimeUnit.SECONDS).equals("GET http://media.example.invalid/video HTTP/1.1"));

            // Refuse the connection before TLS. The request must be tunnelled
            // through this proxy and a refusal must not cause direct retries.
            var https = respond(listener,
                "HTTP/1.1 502 Bad Gateway\r\nContent-Length: 0\r\nConnection: close\r\n\r\n");
            var secure = new Request.Builder().url("https://media.example.invalid/video").build();
            try (var ignored = client.newCall(secure).execute()) {
                throw new AssertionError("HTTPS unexpectedly succeeded");
            } catch (IOException expected) { }
            expect(https.get(5, TimeUnit.SECONDS).equals("CONNECT media.example.invalid:443 HTTP/1.1"));
            try {
                pool.get(false, "localhost", 0);
                throw new AssertionError("invalid port accepted");
            } catch (IllegalArgumentException expected) { }
            var reset = pool.get(false, null, null);
            expect(reset != client && reset.proxy() == null);
            pool.close();
            expect(reset != pool.get(false, null, null));
        } finally {
            pool.close();
        }
        System.out.println("Playback client checks passed for pool reuse, IPv4, HTTP and HTTPS");
    }
}
