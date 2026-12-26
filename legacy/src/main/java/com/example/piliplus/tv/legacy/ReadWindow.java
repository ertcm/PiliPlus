package com.example.piliplus.tv.legacy;

import java.io.IOException;

/**
 * Small, bounded cache for a seekable MP4 source. Stagefright interleaves
 * four-byte reads from distant sample tables with sequential media reads.
 * A single rolling window would reopen HTTPS on every one of those reads.
 * The caller serializes access. Nothing is written to disk.
 */
final class ReadWindow {
    interface Source {
        int read(long position, byte[] target, int offset, int size) throws IOException;
    }

    private static final class Page {
        final byte[] bytes;
        long start, used;
        int size;
        Page(int capacity) { bytes = new byte[capacity]; }
    }

    private final Page[] pages;
    private final Source upstream;
    private long clock;
    private long cursor = -1;
    private long eof = Long.MAX_VALUE;

    ReadWindow(int capacity, Source upstream) {
        if (capacity < 4 || upstream == null) throw new IllegalArgumentException();
        int length = Math.min(32768, capacity / 4);
        pages = new Page[Math.min(32, capacity / length)];
        for (int i = 0; i < pages.length; ++i) pages[i] = new Page(length);
        this.upstream = upstream;
    }

    int read(long at, byte[] out, int offset, int count) throws IOException {
        if (at < 0 || offset < 0 || count < 0 || count > out.length - offset ||
                at > Long.MAX_VALUE - count) throw new IOException("Bad read");
        if (count == 0) return 0;
        int copied = 0;
        while (copied < count && at < eof) {
            Page hit = null, append = null, oldest = null;
            for (Page p : pages) {
                long delta = at - p.start;
                if (delta >= 0 && delta < p.size) {
                    hit = p;
                    break;
                }
                // Keep the initial header until this media source is closed.
                if ((p.size == 0 || p.start != 0) && (oldest == null || p.used < oldest.used))
                    oldest = p;
                if (p.size > 0 && p.size < p.bytes.length && delta >= p.size &&
                        delta < p.bytes.length && (delta == p.size || p.start + p.size == cursor))
                    append = p;
            }
            if (hit != null) {
                hit.used = ++clock;
                int from = (int) (at - hit.start);
                int n = Math.min(count - copied, hit.size - from);
                System.arraycopy(hit.bytes, from, out, offset + copied, n);
                at += n;
                copied += n;
                continue;
            }
            // A/V chunks are often a few tens of KiB apart. Reading a short
            // gap on the same connection is cheaper than a new TLS request.
            long next = at;
            if (append == null && cursor >= 0 && at > cursor &&
                    at - cursor <= (long) pages.length * pages[0].bytes.length / 8) {
                next = cursor;
                for (Page candidate : pages) {
                    if (candidate.size > 0 && candidate.size < candidate.bytes.length &&
                            candidate.start + candidate.size == cursor) {
                        append = candidate;
                        break;
                    }
                }
            }
            Page p = append != null ? append : oldest;
            if (append == null) {
                p.start = next;
                p.size = 0;
            }
            long pos = p.start + p.size;
            int space = (int) Math.min(p.bytes.length - p.size, eof - pos);
            int n = upstream.read(pos, p.bytes, p.size, space);
            if (n == -1) {
                eof = pos;
                break;
            }
            if (n <= 0 || n > space) throw new IOException("Invalid response length");
            p.size += n;
            cursor = pos + n;
            p.used = ++clock;
        }
        return copied == 0 ? -1 : copied;
    }
}
