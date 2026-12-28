package com.example.piliplus.tv.legacy;

import java.io.BufferedInputStream;
import java.io.BufferedOutputStream;
import java.io.DataInputStream;
import java.io.DataOutputStream;
import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.IOException;
import java.util.zip.CRC32;

/** Fixed slots for the first screen of each public page. Never a browsing log. */
final class PublicCoverCache {
    private static final int MAX_BYTES = 128 * 1024;
    private static final long DAY = 24L * 60 * 60 * 1000;
    private final File file;
    private final int generation = LibraryCache.generation();

    static boolean accepts(int type, int index) {
        return Shelf.publicFeed(type) && index >= 0 && index < 8;
    }

    PublicCoverCache(File root, int type, int index) {
        if (!accepts(type, index)) throw new IllegalArgumentException();
        file = root == null ? null : new File(root, "public-cover-" + type + "-" + index);
    }

    private static int checksum(byte[] bytes) {
        CRC32 crc = new CRC32();
        crc.update(bytes);
        return (int) crc.getValue();
    }

    // Include the exact thumbnail and requested size. A reordered page must
    // never display the old occupant's picture, even on a failed refresh.
    byte[] read(String url, int width, long now) {
        if (file == null || !file.isFile()) return null;
        long age = now - file.lastModified();
        if (age < 0 || age >= DAY || file.length() > MAX_BYTES) return null;
        try (DataInputStream input = new DataInputStream(new BufferedInputStream(new FileInputStream(file)))) {
            if (width != input.readInt() || !url.equals(input.readUTF())) return null;
            int length = input.readInt(), crc = input.readInt();
            if (length <= 0 || length > MAX_BYTES) return null;
            byte[] data = new byte[length];
            input.readFully(data);
            return input.read() == -1 && checksum(data) == crc ? data : null;
        } catch (IOException ignored) {
            return null;
        }
    }

    void write(String url, int width, byte[] data) {
        synchronized (LibraryCache.class) {
            if (generation == LibraryCache.generation()) {
                store(url,width,data);
                LibraryCache.afterWrite(file);
            }
        }
    }

    private void store(String url, int width, byte[] data) {
        // DataOutput.writeUTF uses at most three bytes per UTF-16 code unit.
        if (file == null || url.isEmpty() || url.length() > 2048 ||
                url.indexOf('?') >= 0 || url.indexOf('#') >= 0 ||
                data.length == 0 || data.length > MAX_BYTES - 14 - 3 * url.length()) return;
        // A short, interrupted or damaged entry simply becomes a cache miss.
        try (DataOutputStream output = new DataOutputStream(
                new BufferedOutputStream(new FileOutputStream(file)))) {
            output.writeInt(width);
            output.writeUTF(url);
            output.writeInt(data.length);
            output.writeInt(checksum(data));
            output.write(data);
        } catch (IOException ignored) {
            // A full or absent cache directory must not block rendering.
        }
    }
}
