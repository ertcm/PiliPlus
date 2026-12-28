package com.example.piliplus.tv.legacy;

import org.json.JSONArray;
import org.json.JSONException;

import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.IOException;
import java.util.ArrayList;
import java.util.Collections;
import java.util.List;

/** One day of public, anonymous first pages. Never accepts searches or user libraries. */
final class PublicFeedCache {
    private static final long LIFETIME = 24 * 60 * 60 * 1000L;
    private static final int BYTES = 128 * 1024;
    private final File file;
    private final int generation = LibraryCache.generation();
    private final int limit;

    PublicFeedCache(File directory, int type) {
        if (!Shelf.publicFeed(type)) throw new IllegalArgumentException();
        limit = type == Shelf.POPULAR || type == Shelf.RECOMMEND ? 24 : 100;
        // Keep the original on-disk IDs when adding tabs before Popular.
        if (type == Shelf.POPULAR) type = 0;
        else if (type == Shelf.RANK) type = 1;
        else if (type == Shelf.RECOMMEND) type = 2;
        file = directory == null ? null : new File(directory, "public-" + type + ".json");
    }

    List<Video> read(long now) {
        if (file == null || !file.isFile()) return Collections.emptyList();
        long age = now - file.lastModified();
        if (age < 0 || age >= LIFETIME || file.length() > BYTES) {
            file.delete();
            return Collections.emptyList();
        }
        try (FileInputStream in = new FileInputStream(file)) {
            JSONArray page = new JSONArray(new String(Transport.bounded(in, BYTES), "UTF-8"));
            List<Video> result = new ArrayList<>();
            for (int i = 0; i < page.length() && i < limit; i++) {
                Video video = Video.parse(page.optJSONObject(i));
                if (video != null) result.add(video);
            }
            return result;
        } catch (IOException | JSONException ignored) {
            return Collections.emptyList();
        }
    }

    void write(List<Video> items) {
        synchronized (LibraryCache.class) {
            if (generation == LibraryCache.generation()) {
                store(items);
                LibraryCache.afterWrite(file);
            }
        }
    }

    private void store(List<Video> items) {
        if (file == null || items.isEmpty()) return;
        File pending = null;
        try {
            JSONArray page = new JSONArray();
            for (int i = 0; i < items.size() && i < limit; i++)
                page.put(items.get(i).progress(0).json());
            byte[] bytes = page.toString().getBytes("UTF-8");
            if (bytes.length > BYTES) return;
            pending = File.createTempFile("feed", ".tmp", file.getParentFile());
            try (FileOutputStream out = new FileOutputStream(pending)) {
                out.write(bytes);
            }
            if (pending.renameTo(file)) pending = null;
        } catch (IOException ignored) {
            // Full storage is not a network error. Always display the response.
        } finally {
            if (pending != null) pending.delete();
        }
    }
}
