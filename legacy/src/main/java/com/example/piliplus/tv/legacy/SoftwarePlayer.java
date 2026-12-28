package com.example.piliplus.tv.legacy;

import android.annotation.TargetApi;
import android.media.AudioFormat;
import android.media.AudioManager;
import android.media.AudioTrack;
import android.media.MediaCodecInfo;
import android.media.MediaCodecList;
import android.os.Build;
import android.os.Handler;
import android.os.SystemClock;
import android.view.Surface;

import java.io.IOException;
import java.util.Locale;

/** Single-owner JNI decoder. Blocking demux, audio writes and timing run off the UI thread. */
final class SoftwarePlayer {
    static final String[] MODES = {"自动", "系统解码", "兼容软解 · 直出", "兼容软解 · 画布"};
    static final String HELP = "有声音没画面时选画布，画面卡顿时试直出或系统解码。";
    private static final int DIRECT = 2, CANVAS = 3;

    static int compatibleMode(int sdk) { return sdk>=15 && sdk<=18?CANVAS:DIRECT; }

    // Some ICS and Jelly Bean compositors lose CPU-written SurfaceView
    // buffers even while audio, controls and the playback clock advance.
    static boolean useCanvas(int mode, int sdk) {
        return mode == CANVAS || (mode == 0 && sdk >= 15 && sdk <= 18);
    }

    // The audio writer is paced by AudioTrack. After a short underrun that
    // clock can stay a few hundred ms behind wall time indefinitely. Missing
    // the deadline for two frames must never suppress all following frames.
    static final class FrameClock {
        private static final int LATE_MS = 110;
        private long origin = Long.MIN_VALUE;
        private int dropped;
        private int rate=100;

        void rate(int value) {
            if(rate!=value) { rate=value; reset(); }
        }

        long wall(int pts) { return PlaybackRate.wall(pts,rate); }

        void reset() {
            origin = Long.MIN_VALUE;
            dropped = 0;
        }

        void start(int pts, long now) {
            if (origin == Long.MIN_VALUE) origin = now - wall(pts);
        }

        long delay(int pts, long now) {
            start(pts, now);
            long delay = origin + wall(pts) - now;
            if (delay > 1500 || delay < -750) {
                origin = now - wall(pts);
                dropped = 0;
                return 0;
            }
            return Math.max(0, delay);
        }

        boolean present(int pts, long now) {
            start(pts, now);
            if (now - origin - wall(pts) > LATE_MS) {
                if (++dropped <= 2) return false;
                origin = now - wall(pts);
            }
            dropped = 0;
            return true;
        }
    }

    interface Events {
        void prepared(SoftwarePlayer player, int width, int height, int duration);
        void sought(SoftwarePlayer player, int time);
        void finished(SoftwarePlayer player, String error);
    }

    static boolean preferSoftware(int mode) {
        if (mode != 0) return mode == DIRECT || mode == CANVAS;
        if (Build.VERSION.SDK_INT < 16) return true;
        return Build.VERSION.SDK_INT < 21 && !JellyBean.highProfile();
    }

    @TargetApi(16)
    private static final class JellyBean {
        static boolean highProfile() {
            try {
                for (int i = 0; i < MediaCodecList.getCodecCount(); i++) {
                    MediaCodecInfo info = MediaCodecList.getCodecInfoAt(i);
                    if (info.isEncoder() || info.getName().toLowerCase(Locale.US).startsWith("omx.google.")) continue;
                    for (String type : info.getSupportedTypes()) {
                        if (!"video/avc".equalsIgnoreCase(type)) continue;
                        for (MediaCodecInfo.CodecProfileLevel p : info.getCapabilitiesForType(type).profileLevels)
                            if (p.profile == MediaCodecInfo.CodecProfileLevel.AVCProfileHigh) return true;
                    }
                }
            } catch (RuntimeException | LinkageError ignored) {
                // Some early codecs throw rather than returning an empty profile list.
            }
            return false;
        }
    }

    private final Handler ui;
    private final Surface surface;
    private final BitmapVideo bitmap;
    private final MediaReader source;
    private final Events events;
    private final Object lock = new Object();
    private volatile boolean stopped;
    private volatile int position;
    private boolean running, seeking;
    private int target = -1;
    private float gain = 1;
    private AudioTrack track;
    private final FrameClock clock = new FrameClock();
    private boolean first = true;

    SoftwarePlayer(Handler ui, Surface surface, BitmapVideo bitmap, MediaReader source, Events events) {
        this.ui = ui;
        this.surface = surface;
        this.bitmap = bitmap;
        this.source = source;
        this.events = events;
    }

    void prepare() {
        new Thread(() -> {
            String error = null;
            try {
                System.loadLibrary("pili_compat");
                int status = decode(surface, bitmap);
                if (source.failure != null) error = source.failure;
                else if (status != 0) error = "无法软解该视频（" + status + "）";
            } catch (OutOfMemoryError e) {
                error = "解码内存不足，可尝试 360P 或系统解码";
            } catch (LinkageError e) {
                error = "此处理器无法使用兼容软解，请切换系统解码";
            } catch (RuntimeException e) {
                error = "兼容软解初始化失败";
            } finally {
                synchronized (lock) {
                    if (track != null) {
                        track.release();
                        track = null;
                    }
                }
                source.close();
            }
            final String result = error;
            if (!stopped) ui.post(() -> events.finished(this, result));
        }, "legacy-av").start();
    }

    void play(boolean active) {
        synchronized (lock) {
            if (running == active || stopped) return;
            running = active;
            clock.reset();
            if (track != null) {
                if (active) track.play(); else track.pause();
            }
            lock.notifyAll();
        }
    }

    boolean rate(int value) {
        synchronized(lock) {
            if(stopped) return false;
            if(track!=null) {
                if(Build.VERSION.SDK_INT>=23) PlaybackRate.Modern.set(track,value);
                else if(track.setPlaybackRate(441*value)!=AudioTrack.SUCCESS) return false;
            }
            clock.rate(value);
            lock.notifyAll();
            return true;
        }
    }

    volatile Loudness.Filter filter;

    void volume(float level) {
        synchronized (lock) {
            gain = level;
            if (track != null) track.setStereoVolume(gain, gain);
        }
    }

    int position() { return position; }

    void seek(int ms) {
        synchronized (lock) {
            target = ms;
            position = ms;
            lock.notifyAll();
        }
    }

    void release() {
        synchronized (lock) {
            stopped = true;
            if (track != null) track.pause();
            lock.notifyAll();
        }
        source.close();
    }

    // The following methods are called only from the decode thread.
    private native int decode(Surface surface, BitmapVideo bitmap);

    private int readAt(long offset, byte[] data, int length) {
        if (stopped) return -1;
        try { return source.read(offset, data, 0, length); }
        catch (IOException e) { return -2; }
    }

    private long size() { return source.size(); }

    private void format(int w, int h, int duration, boolean sound) {
        synchronized (lock) {
            if (stopped) return;
            if (sound) {
                int minimum = AudioTrack.getMinBufferSize(44100, AudioFormat.CHANNEL_OUT_STEREO,
                        AudioFormat.ENCODING_PCM_16BIT);
                if (minimum <= 0) throw new IllegalStateException("Audio unavailable");
                track = new AudioTrack(AudioManager.STREAM_MUSIC, 44100, AudioFormat.CHANNEL_OUT_STEREO,
                        AudioFormat.ENCODING_PCM_16BIT, Math.max(minimum, 32768), AudioTrack.MODE_STREAM);
                if (track.getState() != AudioTrack.STATE_INITIALIZED)
                    throw new IllegalStateException("Audio not initialized");
                track.setStereoVolume(gain, gain);
            }
        }
        ui.post(() -> events.prepared(this, w, h, duration));
    }

    private int nextAction() throws InterruptedException {
        synchronized (lock) {
            while (!stopped && !running && target < 0 && !seeking && !first) lock.wait();
            if (stopped) return -1;
            if (target < 0) return -2;
            int next = target;
            target = -1;
            seeking = true;
            clock.reset();
            if (track != null) {
                track.pause();
                track.flush();
                if (running) track.play();
            }
            return next;
        }
    }

    private boolean video(int ms) throws InterruptedException {
        synchronized (lock) {
            if (stopped || target >= 0) return false;
            if (first || seeking) {
                first = false;
                position = ms;
                clock.reset();
                if (seeking) {
                    seeking = false;
                    ui.post(() -> events.sought(this, ms));
                }
                return true;
            }
            if (!running) return false;
            long delay;
            while (running && !stopped && target < 0 &&
                    (delay = clock.delay(ms, SystemClock.uptimeMillis())) > 0)
                lock.wait(delay);
            if (stopped || !running || target >= 0) return false;
            position = ms;
            return clock.present(ms, SystemClock.uptimeMillis());
        }
    }

    private void audio(byte[] pcm, int bytes, int ms) {
        AudioTrack output;
        synchronized (lock) {
            if (stopped || !running || target >= 0 || track == null) return;
            clock.start(ms, SystemClock.uptimeMillis());
            output = track;
        }
        Loudness.Filter leveling=filter;
        if(leveling!=null) leveling.process(pcm,bytes);
        int done = 0;
        while (done < bytes && !stopped) {
            int n = output.write(pcm, done, bytes - done);
            if (n <= 0) return;
            done += n;
        }
    }
}
