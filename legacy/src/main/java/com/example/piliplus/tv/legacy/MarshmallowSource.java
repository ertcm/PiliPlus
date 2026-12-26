package com.example.piliplus.tv.legacy;

import android.annotation.TargetApi;
import android.media.MediaDataSource;
import android.media.MediaPlayer;

import java.io.IOException;

/** Isolate the API 23 superclass so Dalvik never has to resolve it. */
@TargetApi(23)
final class MarshmallowSource extends MediaDataSource {
    private final MediaReader reader;

    static void install(MediaPlayer player, MediaReader source) {
        player.setDataSource(new MarshmallowSource(source));
    }

    private MarshmallowSource(MediaReader reader) { this.reader = reader; }

    @Override public int readAt(long position, byte[] data, int offset, int size) throws IOException {
        try {
            return reader.read(position, data, offset, size);
        } catch (OutOfMemoryError low) {
            reader.failure = Transport.explain(low);
            throw new IOException(reader.failure);
        }
    }

    @Override public long getSize() { return reader.size(); }
    @Override public void close() { reader.close(); }
}
