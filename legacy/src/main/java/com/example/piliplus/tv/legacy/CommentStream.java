package com.example.piliplus.tv.legacy;

import java.io.BufferedInputStream;
import java.io.IOException;
import java.io.InputStream;
import java.util.zip.GZIPInputStream;
import java.util.zip.Inflater;
import java.util.zip.InflaterInputStream;

/** Some comment servers return raw DEFLATE without a Content-Encoding header. */
final class CommentStream {
    static InputStream open(InputStream raw, int maxBytes) throws IOException {
        BufferedInputStream in = new BufferedInputStream(raw);
        in.mark(4);
        int first = in.read(), second = in.read();
        in.reset();
        InputStream decoded = in;
        if (first == 31 && second == 139) decoded = new GZIPInputStream(in);
        else if (first >= 0 && first != '<' && first != 239 && first != ' ' &&
                first != '\n' && first != '\r' && first != '\t') {
            boolean zlib = (first & 15) == 8 && second >= 0 && ((first << 8) + second) % 31 == 0;
            final Inflater codec = new Inflater(!zlib);
            decoded = new InflaterInputStream(in, codec) {
                @Override public void close() throws IOException {
                    try { super.close(); }
                    finally { codec.end(); }
                }
            };
        }
        final InputStream stream = decoded;
        return new InputStream() {
            private int remaining = maxBytes;

            private int consume(int n) throws IOException {
                if (n > remaining) throw new Transport.Failure("弹幕文件过大，请关闭弹幕后播放");
                if (n > 0) remaining -= n;
                return n;
            }

            @Override public int read() throws IOException {
                int item = stream.read();
                if (item >= 0) consume(1);
                return item;
            }

            @Override public int read(byte[] b, int off, int len) throws IOException {
                return consume(stream.read(b, off, Math.min(remaining + 1, len)));
            }

            @Override public void close() throws IOException { stream.close(); }
        };
    }
}
