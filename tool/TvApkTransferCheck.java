// Run with the compiled release classes, Kotlin stdlib, OkHttp and Okio on the classpath.
// Synthetic responses keep this test offline and exercise the actual file writer.
import com.example.piliplus.TvApkTransfer;
import java.io.File;
import java.io.IOException;
import java.nio.file.Files;
import java.util.List;
import java.util.Objects;
import java.util.concurrent.atomic.AtomicInteger;
import kotlin.Unit;
import okhttp3.*;

class TvApkTransferCheck {
    static final List<String> sources = List.of("https://a.example/file", "https://b.example/file");

    static void check(boolean ok) {
        if (!ok) throw new AssertionError();
    }

    static Response reply(Interceptor.Chain chain, int code, String text, String range) {
        var result = new Response.Builder().request(chain.request()).protocol(Protocol.HTTP_1_1)
            .code(code).message("test").body(ResponseBody.create(text.getBytes(), null));
        if (range != null) result.header("Content-Range", range);
        return result.build();
    }

    static void run(File file, String initial, int calls, Interceptor response) throws Exception {
        Files.writeString(file.toPath(), initial);
        var count = new AtomicInteger();
        var client = new OkHttpClient.Builder().addInterceptor(chain -> {
            int attempt = count.getAndIncrement();
            check(chain.request().url().toString().equals(sources.get(attempt % 2)));
            check("identity".equals(chain.request().header("Accept-Encoding")));
            check(chain.request().header("Accept") == null);
            String expected = file.length() > 0 ? "bytes=" + file.length() + "-" : null;
            check(Objects.equals(expected, chain.request().header("Range")));
            return response.intercept(chain);
        }).build();
        new TvApkTransfer(sources, 6L, file, (n,total,rate,index,detail) -> Unit.INSTANCE, client)
            .run(f -> {
                try { return Files.readString(f.toPath()).equals("abcdef"); }
                catch (IOException e) { throw new AssertionError(e); }
            });
        check(count.get() == calls && Files.readString(file.toPath()).equals("abcdef"));
    }

    public static void main(String[] args) throws Exception {
        var file = File.createTempFile("tv-transfer", ".part");
        try {
            run(file, "abc", 1, c -> reply(c, 206, "def", "bytes 3-5/6"));
            run(file, "abc", 1, c -> reply(c, 200, "abcdef", null));
            run(file, "abcdef", 0, c -> { throw new AssertionError(); });
            run(file, "abc", 2, c -> {
                check(file.length() == 3);
                return reply(c, 206, "def", c.request().url().host().startsWith("a.")
                    ? "bytes 1-3/6" : "bytes 3-5/6");
            });
            run(file, "abc", 2, c -> file.length() == 0 ? reply(c, 200, "abcdef", null)
                : reply(c, 416, "", null));
            run(file, "abc", 2, c -> file.length() == 0 ? reply(c, 200, "abcdef", null)
                : reply(c, 206, "xyz", "bytes 3-5/6"));
            run(file, "abc", 2, c -> {
                if (c.request().url().host().startsWith("a.")) throw new IOException("offline");
                check(file.length() == 3);
                return reply(c, 206, "def", "bytes 3-5/6");
            });
            Files.writeString(file.toPath(), "abc");
            var paused = new TvApkTransfer(sources, 6L, file,
                (n,total,rate,index,detail) -> Unit.INSTANCE, r -> { throw new AssertionError(); });
            paused.pause();
            try {
                paused.run(f -> true);
                throw new AssertionError();
            } catch (Exception expected) {
                check(expected instanceof InterruptedException);
                check(Files.readString(file.toPath()).equals("abc"));
            }
            Files.writeString(file.toPath(), "ab");
            var parts = new AtomicInteger();
            var capped = new OkHttpClient.Builder().addInterceptor(chain -> {
                int start = parts.getAndIncrement() == 0 ? 2 : 4;
                check(chain.request().header("Range").equals("bytes=" + start + "-"));
                return reply(chain, 206, start == 2 ? "cd" : "ef",
                        "bytes " + start + "-" + (start + 1) + "/6");
            }).build();
            new TvApkTransfer(List.of(sources.get(0)), 6L, file,
                    (n,total,rate,index,detail) -> Unit.INSTANCE, capped).run(f -> f.length() == 6);
            check(parts.get() == 2 && Files.readString(file.toPath()).equals("abcdef"));
            new TvApkTransfer(sources, 0L, file,
                    (n,total,rate,index,detail) -> Unit.INSTANCE,
                    r -> { throw new AssertionError(); }).run(f -> f.length() == 6);
            Files.writeString(file.toPath(), "ab");
            var during = new TvApkTransfer[1];
            var single = new OkHttpClient.Builder().addInterceptor(c -> reply(c, 206, "cdef", "bytes 2-5/6")).build();
            during[0] = new TvApkTransfer(sources, 6L, file,
                    (n,total,rate,index,detail) -> {
                        if (n == total) during[0].pause();
                        return Unit.INSTANCE;
                    }, single);
            try {
                during[0].run(f -> {throw new AssertionError();});
                throw new AssertionError();
            } catch (Exception expected) {
                check(expected instanceof InterruptedException);
            }
            check(Files.readString(file.toPath()).equals("abcdef"));
            Files.writeString(file.toPath(), "ab");
            var api = new OkHttpClient.Builder().addInterceptor(chain -> {
                check("application/vnd.github.raw+json".equals(chain.request().header("Accept")));
                check("bytes=2-".equals(chain.request().header("Range")));
                return reply(chain, 206, "cdef", "bytes 2-5/6");
            }).build();
            new TvApkTransfer(List.of("https://api.github.com/repos/ertcm/PiliPlus/contents/test.apk?ref=demo"),
                6L, file, (n,total,rate,index,detail) -> Unit.INSTANCE, api).run(f -> f.length() == 6L);
            check(Files.readString(file.toPath()).equals("abcdef"));
            System.out.println("12 transfer checks passed");
        } finally {
            Files.deleteIfExists(file.toPath());
        }
    }
}
