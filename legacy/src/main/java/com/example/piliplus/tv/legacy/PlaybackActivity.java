package com.example.piliplus.tv.legacy;

import android.app.Activity;
import android.app.Dialog;
import android.content.Context;
import android.media.AudioManager;
import android.media.MediaPlayer;
import android.os.Bundle;
import android.os.Handler;
import android.os.SystemClock;
import android.view.Gravity;
import android.view.KeyEvent;
import android.view.SurfaceHolder;
import android.view.SurfaceView;
import android.view.View;
import android.widget.FrameLayout;

import java.io.IOException;
import java.lang.ref.WeakReference;
import java.util.ArrayList;
import java.util.Collections;
import java.util.List;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

import static com.example.piliplus.tv.legacy.Tv.*;

/** A single system decoder per screen. Requests never outlive their video part. */
public final class PlaybackActivity extends Activity implements SurfaceHolder.Callback,
        AudioManager.OnAudioFocusChangeListener, SoftwarePlayer.Events {
    private final Handler ui = new Handler();
    private final ExecutorService workers = Executors.newFixedThreadPool(4);
    private SurfaceView surface;
    private BitmapVideo bitmap;
    private FrameLayout root;
    private PlaybackHud hud;
    private Tv tv;
    private Preferences prefs;
    private AudioManager audio;
    private Video video;
    private MediaPlayer player;
    private SoftwarePlayer software;
    private Catalog.Stream playingStream;
    private boolean soft;
    private MediaBridge bridge;
    private MediaReader reader;
    private Catalog source, skipTask, partsTask;
    private Transport commentsTask;
    private SponsorBlock block;
    private SegmentEditor editor;
    private SegmentPreview draftPreview;
    private Runnable backToEditor;
    private SponsorBlock.Segment manual;
    private String blockStatus, lastFailure;
    private int position, duration, quality, requested, videoW, videoH;
    private int pending = -1, resumeThrough;
    private long hideAt, undoUntil, saveAt, seekSince, lastAdvance;
    private boolean foreground, hasSurface, ready, playing, waiting, failed, ended, alternate;
    private boolean muted, duck, focus, resumeAfterFocus, playOnReady = true;
    private boolean commentsFailed, resumePrecisely, keptBlocks;
    private long commentsCid;
    private Dialog partsDialog;
    // Tv owns open windows. Do not keep detached lists, editors or a previous
    // part's segment actions alive for the rest of a long playback session.
    private WeakReference<Tv.MenuDialog> playerPanel = new WeakReference<>(null);
    private WeakReference<Tv.MenuDialog> marksPanel = new WeakReference<>(null);
    private int marksPanelTime;

    @Override protected void onCreate(Bundle state) {
        super.onCreate(state);
        video = Video.restore(getIntent().getStringExtra("video"));
        if (state != null) video = Video.restore(state.getString("video"));
        if (video == null || video.cid <= 0) { finish(); return; }
        prefs = new Preferences(this);
        tv = new Tv(this);
        tv.bindBack(this::navigateBack);
        requested = prefs.qn();
        audio = (AudioManager) getSystemService(Context.AUDIO_SERVICE);
        setVolumeControlStream(AudioManager.STREAM_MUSIC);
        position = video.position;
        resumeThrough = video.watchUntil;
        root = new FrameLayout(this);
        surface = new SurfaceView(this);
        surface.getHolder().addCallback(this);
        root.addView(surface, new FrameLayout.LayoutParams(FILL, FILL, Gravity.CENTER));
        hud = new PlaybackHud(this, tv, prefs);
        root.addView(hud, FILL, FILL);
        hud.setOnClickListener(v -> toggleOrSkip());
        hud.setOnLongClickListener(v -> { menu(); return true; });
        hud.prompt.setOnClickListener(v -> toggleOrSkip());
        setContentView(root);
        hud.message("正在获取播放地址…");
    }

    @Override protected void onResume() {
        super.onResume();
        if (video == null) return;
        foreground = true;
        if (hasSurface && ready) {
            if (playOnReady && !playing) resumePlay();
            ui.removeCallbacks(tick);
            ui.post(tick);
        } else if (hasSurface) startIfNeeded();
    }

    @Override public void surfaceCreated(SurfaceHolder holder) {
        hasSurface = true;
        if (foreground) startIfNeeded();
    }

    @Override public void surfaceChanged(SurfaceHolder holder, int format, int w, int h) { resize(); }

    @Override public void surfaceDestroyed(SurfaceHolder holder) {
        hasSurface = false;
        releaseMedia();
    }

    private void resize() {
        if (videoW <= 0 || videoH <= 0 || root.getWidth() == 0 || root.getHeight() == 0) return;
        float scale = Math.min(root.getWidth() / (float) videoW, root.getHeight() / (float) videoH);
        int w = Math.round(videoW * scale), h = Math.round(videoH * scale);
        View output = bitmap != null ? bitmap : surface;
        if (output.getWidth() != w || output.getHeight() != h)
            output.setLayoutParams(new FrameLayout.LayoutParams(w, h, Gravity.CENTER));
    }

    private void startIfNeeded() {
        if (player != null || software != null || source != null || failed || ended) return;
        loadStream(false);
        loadBlocks();
        loadComments();
    }

    private void loadStream(boolean second) {
        releaseMedia(second);
        if (!foreground || !hasSurface) return;
        alternate = second;
        if (!second) {
            soft = SoftwarePlayer.preferSoftware(prefs.option("decoder", 0));
            lastFailure = null;
        }
        failed = ended = false;
        duration = video.duration * 1000;
        quality = second ? 16 : requested;
        hud.message(second ? "正在切换兼容线路 · 360P" : "正在获取播放地址…");
        showControls();
        final Catalog request = source = new Catalog();
        final Video part = video;
        final int qn = quality;
        final boolean direct = soft || android.os.Build.VERSION.SDK_INT >= 23;
        workers.execute(() -> {
            try {
                Catalog.Stream result = request.stream(part, qn);
                MediaBridge local = direct ? null : new MediaBridge(result);
                ui.post(() -> {
                    if (source != request || !foreground || !hasSurface) {
                        if (local != null) local.close();
                        return;
                    }
                    bridge = local;
                    playingStream = result;
                    if (local == null && !allocateReader()) return;
                    quality = result.quality;
                    prepare();
                });
            } catch (Exception | OutOfMemoryError ex) {
                ui.post(() -> {
                    if (source == request) problem(Transport.explain(ex),
                            ex instanceof IOException && !(ex instanceof Transport.Failure));
                });
            }
        });
    }

    private final Runnable deadline = () -> problem("等待视频超时，请检查网络或切换画质", true);

    private boolean allocateReader() {
        try {
            reader = new MediaReader(playingStream);
            return true;
        } catch (OutOfMemoryError low) {
            problem(Transport.explain(low), false);
            return false;
        }
    }

    private void prepare() {
        try {
            hud.message("正在缓冲视频…");
            if (soft) {
                if (SoftwarePlayer.useCanvas(prefs.option("decoder", 0), android.os.Build.VERSION.SDK_INT)) {
                    bitmap = new BitmapVideo(this);
                    root.addView(bitmap, 1, new FrameLayout.LayoutParams(FILL, FILL, Gravity.CENTER));
                }
                software = new SoftwarePlayer(ui, surface.getHolder().getSurface(), bitmap, reader, this);
                software.prepare();
                ui.postDelayed(deadline, 20000);
                return;
            }
            MediaPlayer mp = player = new MediaPlayer();
            mp.setAudioStreamType(AudioManager.STREAM_MUSIC);
            mp.setDisplay(surface.getHolder());
            mp.setScreenOnWhilePlaying(true);
            mp.setOnVideoSizeChangedListener((p, w, h) -> {
                if (player != p) return;
                videoW = w;
                videoH = h;
                resize();
            });
            mp.setOnPreparedListener(p -> {
                if (p != player || !foreground) return;
                begin(p.getDuration());
            });
            mp.setOnSeekCompleteListener(p -> {
                if (player != p || !ready) return;
                seeked(p.getCurrentPosition());
            });
            mp.setOnInfoListener((p, what, extra) -> {
                if (player != p) return true;
                if (what == MediaPlayer.MEDIA_INFO_BUFFERING_START || what == MediaPlayer.MEDIA_INFO_BUFFERING_END) {
                    waiting = what == MediaPlayer.MEDIA_INFO_BUFFERING_START;
                    hud.message(waiting ? "正在缓冲视频…" : null);
                    hud.comments.sync(position, playing && !waiting);
                }
                return true;
            });
            mp.setOnCompletionListener(p -> {
                if (p != player || !ready) return;
                completed();
            });
            mp.setOnErrorListener((p, what, extra) -> {
                if (player == p) ui.post(() -> {
                    if (player == p) problem("系统解码失败（" + what + " / " + extra + "）", true);
                });
                return true;
            });
            if (android.os.Build.VERSION.SDK_INT >= 23) MarshmallowSource.install(mp, reader);
            else mp.setDataSource(bridge.address());
            mp.prepareAsync();
            ui.postDelayed(deadline, 20000);
        } catch (OutOfMemoryError low) {
            problem(Transport.explain(low), false);
        } catch (IOException | RuntimeException ex) {
            problem("无法打开视频，请尝试其他画质", true);
        }
    }

    @Override public void prepared(SoftwarePlayer owner, int width, int height, int length) {
        if (software != owner || !foreground) return;
        videoW = width;
        videoH = height;
        resize();
        begin(length);
    }

    @Override public void sought(SoftwarePlayer owner, int time) {
        if (software == owner && ready) seeked(time);
    }

    @Override public void finished(SoftwarePlayer owner, String error) {
        if (owner != software) return;
        if (error == null) completed();
        else problem(error, true);
    }

    private void begin(int length) {
        ui.removeCallbacks(deadline);
        ready = true;
        if (length > 0) duration = length;
        refreshPanels();
        restoreWatchThrough();
        hud.message(null);
        boolean precise = resumePrecisely || undoUntil == Long.MAX_VALUE;
        resumePrecisely = false;
        if (position > 0 && position < (precise ? duration : duration - 3000)) seek(position, false);
        else position = 0;
        if (!ready) return;
        if (playOnReady) resumePlay();
        else showControls();
        ui.removeCallbacks(tick);
        ui.post(tick);
    }

    private void seeked(int time) {
        seekSince = 0;
        lastAdvance = SystemClock.uptimeMillis();
        position = Math.max(0, time);
        if (undoUntil == Long.MAX_VALUE) {
            undoUntil = lastAdvance + 5000;
            hud.prompt.setVisibility(View.VISIBLE);
        }
        hud.comments.seek(position);
        if (!waiting) hud.message(null);
        if (draftPreview != null) {
            muted = draftPreview.silent(position);
            applyVolume();
        } else if (block != null && !waiting) {
            muted = !(editor != null && editor.recording()) && block.muteAt(position, duration);
            applyVolume();
        }
    }

    private final Runnable expireEnding = () -> {
        if (!ended) return;
        undoUntil = 0;
        hud.message("已播完    按确定重播，菜单键选集");
    };

    private void completed() {
        if (draftPreview != null) {
            // Short videos can reach EOF between two UI ticks. The software
            // decoder has exited, so reopen it at the saved position.
            Runnable back = backToEditor;
            discardPreview();
            resumePrecisely = true;
            loadStream(false);
            if (foreground && back != null) back.run();
            return;
        }
        boolean undo = block != null && undoUntil > SystemClock.uptimeMillis();
        ended = true;
        position = duration;
        save();
        releaseMedia();
        refreshPanels();
        showControls();
        if (undo) {
            undoUntil = SystemClock.uptimeMillis() + 5000;
            hud.message("已跳至片尾    按确定撤销");
            ui.postDelayed(expireEnding, 5000);
        } else expireEnding.run();
    }

    private void problem(String reason, boolean tryOther) {
        if (bridge != null && bridge.failure != null) reason = bridge.failure;
        else if (reader != null && reader.failure != null) reason = reader.failure;
        else if (tryOther && playingStream != null && !soft && prefs.option("decoder", 0) == 0 &&
                foreground && hasSurface) {
            Catalog.Stream reuse = playingStream;
            releaseMedia(true);
            soft = true;
            playingStream = reuse;
            if (!allocateReader()) return;
            tv.note("系统解码未成功，已切换兼容软解");
            prepare();
            return;
        }
        if (tryOther && quality > 16 && !alternate && foreground && hasSurface) {
            lastFailure = reason;
            loadStream(true);
            return;
        }
        releaseMedia();
        failed = true;
        refreshPanels();
        String why = lastFailure == null || reason.equals(lastFailure) ? reason :
                lastFailure + "\n360P 也未能播放 · " + reason;
        hud.message(why + "\n按确定重试    菜单键设置    返回退出");
        showControls();
    }

    private void resumePlay() {
        if (!ready || !foreground) return;
        if (!focus) {
            focus = audio.requestAudioFocus(this, AudioManager.STREAM_MUSIC, AudioManager.AUDIOFOCUS_GAIN)
                    == AudioManager.AUDIOFOCUS_REQUEST_GRANTED;
            if (!focus) { hud.message("其他应用正在使用声音，按确定重试"); return; }
        }
        try {
            if (software != null) software.play(true);
            else player.start();
            surface.setKeepScreenOn(true);
            playing = true;
            playOnReady = true;
            lastAdvance = SystemClock.uptimeMillis();
            if (!waiting) hud.message(null);
            showControls();
        } catch (IllegalStateException e) { problem("启动播放器失败", true); }
    }

    private void pause() {
        playOnReady = false;
        if (!ready || !playing) return;
        playing = false;
        surface.setKeepScreenOn(false);
        try {
            if (software != null) software.play(false);
            else player.pause();
        } catch (IllegalStateException ignored) {}
        hud.comments.sync(position, false);
        showControls();
        save();
    }

    @Override public void onAudioFocusChange(int change) {
        if (change == AudioManager.AUDIOFOCUS_GAIN) {
            duck = false;
            applyVolume();
            if (resumeAfterFocus && foreground) resumePlay();
            resumeAfterFocus = false;
        } else if (change == AudioManager.AUDIOFOCUS_LOSS_TRANSIENT_CAN_DUCK) {
            duck = true;
            applyVolume();
        } else {
            if (draftPreview != null) finishPreview(false);
            resumeAfterFocus = playing && change == AudioManager.AUDIOFOCUS_LOSS_TRANSIENT;
            pause();
            if (change == AudioManager.AUDIOFOCUS_LOSS) focus = false;
        }
    }

    private void applyVolume() {
        if (!ready) return;
        float gain = muted ? 0f : duck ? 0.25f : 1f;
        try {
            if (software != null) software.volume(gain);
            else player.setVolume(gain, gain);
        } catch (IllegalStateException ignored) {}
    }

    private void restoreWatchThrough() {
        if (block != null && duration > 0 && resumeThrough > position && resumeThrough <= duration + 1500L)
            block.watchThrough(resumeThrough);
    }

    private boolean anyRule() {
        if (prefs.sponsor()) {
            for (int mode : prefs.modes()) if (mode != SponsorBlock.OFF) return true;
        }
        return false;
    }

    private void applyBlockRules() {
        if (!anyRule()) { loadBlocks(); return; }
        if (block != null) {
            // No new network call for each key press. Keep the undo window and
            // "skip once" history for the current part.
            block.configure(prefs.modes(), prefs.minimumMs());
            manual = null;
            updateHud();
        } else if (skipTask == null) loadBlocks();
    }

    private String blockCaption() {
        if (block == null || !ready) return blockStatus == null ? "" : blockStatus;
        int total = block.visibleCount(duration);
        String status = total == 0 ? "暂无可用片段" : total + " 个片段";
        if (skipTask != null) return status + " · 更新中";
        return keptBlocks ? status + " · 更新失败，已保留" : status;
    }

    private void loadBlocks() {
        if (skipTask != null) skipTask.net.cancel();
        skipTask = null;
        keptBlocks = false;
        if (!anyRule()) {
            SponsorBlock.recent.clear();
            if (block != null) resumeThrough = block.watchUntil(position);
            block = null;
            manual = null;
            undoUntil = 0;
            muted = false;
            applyVolume();
            hud.prompt.setVisibility(View.GONE);
            blockStatus = prefs.sponsor() ? "所有类型均已禁用" : "已关闭";
            updateHud();
            return;
        }
        // Reopening a video can otherwise miss an early mark while the old
        // device reconnects. Always revalidate, even after an in-memory hit.
        if (prefs.paused()) SponsorBlock.recent.clear();
        else if (block == null) {
            List<SponsorBlock.Segment> previous = SponsorBlock.recent.get(video.key(), SystemClock.elapsedRealtime());
            if (previous != null) {
                block = new SponsorBlock(previous, prefs.modes(), prefs.minimumMs());
                restoreWatchThrough();
                updateHud();
            }
        }
        blockStatus = "正在查询片段";
        Catalog fetch = skipTask = new Catalog();
        Video part = video;
        workers.execute(() -> {
            try {
                List<SponsorBlock.Segment> result = fetch.segments(part);
                ui.post(() -> {
                    if (skipTask != fetch) return;
                    skipTask = null;
                    if (!prefs.paused() && prefs.sponsor())
                        SponsorBlock.recent.remember(part.key(), result, SystemClock.elapsedRealtime());
                    if (block == null) {
                        block = new SponsorBlock(result, prefs.modes(), prefs.minimumMs());
                        restoreWatchThrough();
                    } else {
                        block.replaceMarks(result);
                        manual = null;
                    }
                    blockStatus = result.isEmpty() ? "暂无片段" : result.size() + " 个片段";
                    refreshPanels();
                    updateHud();
                });
            } catch (Exception | OutOfMemoryError e) {
                ui.post(() -> {
                    if (skipTask != fetch) return;
                    skipTask = null;
                    blockStatus = Transport.explain(e);
                    keptBlocks = block != null;
                    refreshPanels();
                    if (keptBlocks && foreground) tv.note("空降助手更新失败，已保留当前片段");
                });
            }
        });
    }

    private void loadComments() {
        if (commentsTask != null) commentsTask.cancel();
        commentsTask = null;
        commentsFailed = false;
        long cid = video.cid;
        if (!prefs.danmaku() || cid != commentsCid) {
            commentsCid = 0;
            hud.comments.show(Collections.emptyList(), position);
        }
        if (!prefs.danmaku()) return;
        Transport fetch = commentsTask = new Transport();
        boolean light = prefs.light();
        workers.execute(() -> {
            try {
                List<Comments.Row> result = Comments.load(fetch, cid, light);
                ui.post(() -> {
                    if (commentsTask != fetch) return;
                    commentsTask = null;
                    commentsCid = cid;
                    hud.comments.show(result, position);
                    refreshPanels();
                });
            } catch (Exception | OutOfMemoryError e) {
                ui.post(() -> {
                    if (commentsTask == fetch) {
                        commentsTask = null;
                        commentsFailed = true;
                        refreshPanels();
                        if (BuildConfig.DEBUG) android.util.Log.d("LegacyPlayback",
                                "comments " + e.getClass().getSimpleName() + " " + Transport.explain(e));
                        if (foreground) tv.note(hud.comments.hasRows() ? "更新失败，已保留当前弹幕" :
                                "弹幕暂不可用 · 菜单键可重新加载");
                    }
                });
            }
        });
    }

    private void startPreview(SegmentDraft draft, boolean effect, Runnable back) {
        if (!foreground || !ready || draftPreview != null) {
            if (foreground) tv.note("等待播放器就绪，草稿已保留");
            return;
        }
        ui.removeCallbacks(commitSeek);
        pending = -1;
        manual = null;
        undoUntil = 0;
        muted = false;
        applyVolume();
        if (playing && seekSince == 0) save();
        draftPreview = new SegmentPreview(draft, effect, position, duration);
        backToEditor = back;
        prompt(draftPreview.label);
        seek(draftPreview.from, false);
        if (draftPreview != null && !playing) resumePlay();
        if (draftPreview != null && !playing) finishPreview(true);
    }

    private void discardPreview() {
        if (draftPreview == null) return;
        position = draftPreview.origin;
        draftPreview = null;
        backToEditor = null;
        playOnReady = false;
        hud.prompt.setVisibility(View.GONE);
        muted = false;
        applyVolume();
    }

    private void finishPreview(boolean reopen) {
        if (draftPreview == null) return;
        Runnable back = backToEditor;
        pause();
        discardPreview();
        if (ready) {
            seek(position, false);
            showControls();
        }
        if (reopen && foreground && back != null) back.run();
    }

    private void checkMarks(long now) {
        if (pending >= 0 || seekSince != 0 || waiting) return;
        if (draftPreview != null) {
            int step = draftPreview.step(position);
            if (step == SegmentPreview.RETURN) finishPreview(true);
            else if (step >= 0) seek(step, false);
            else {
                boolean silent = draftPreview.silent(position);
                if (muted != silent) {
                    muted = silent;
                    applyVolume();
                }
            }
            return;
        }
        if (editor != null && editor.recording() && prefs.sponsor()) {
            if (muted) { muted = false; applyVolume(); }
            manual = null;
            undoUntil = 0;
            prompt("标记中    红键或「空降助手」标记终点");
            return;
        }
        if (block == null) {
            hud.prompt.setVisibility(View.GONE);
            return;
        }
        boolean silence = block.muteAt(position, duration);
        if (muted != silence) {
            muted = silence;
            applyVolume();
        }
        SponsorBlock.Segment automatic = block.at(position, duration, true);
        if (automatic != null && playing) {
            skip(automatic);
            return;
        }
        if (now < undoUntil) return;
        manual = block.at(position, duration, false);
        if (manual != null && manual.mute()) {
            prompt((block.manualMute(manual) ? "确定恢复声音" : "确定静音") + "  ·  " + manual.name());
        } else if (manual != null) prompt("确定跳过  ·  " + manual.name());
        else if (silence) prompt("空降助手  ·  片段静音");
        else hud.prompt.setVisibility(View.GONE);
    }

    private void prompt(String text) {
        if (!text.contentEquals(hud.prompt.getText())) hud.prompt.setText(text);
        hud.prompt.setVisibility(View.VISIBLE);
    }

    private void skip(SponsorBlock.Segment segment) {
        int to = block.skip(segment, position, duration);
        prompt("已跳过" + segment.name() + "    确定撤销");
        // The five seconds begin only when the decoder has landed.
        undoUntil = Long.MAX_VALUE;
        manual = null;
        if (to >= duration) completed();
        else seek(to, false);
    }

    private void toggleOrSkip() {
        if (draftPreview != null) { finishPreview(true); return; }
        if (ended && block != null && undoUntil > SystemClock.uptimeMillis()) {
            int target = block.undo();
            if (target >= 0) {
                resumePrecisely = playOnReady = true;
                position = target;
                loadStream(false);
                return;
            }
        }
        if (failed || ended) {
            if (ended) {
                position = resumeThrough = 0;
                block = null;
            }
            playOnReady = true;
            loadStream(false);
            loadBlocks();
            loadComments();
        } else if (block != null && undoUntil > SystemClock.uptimeMillis()) {
            int target = block.undo();
            undoUntil = 0;
            hud.prompt.setVisibility(View.GONE);
            if (target >= 0) {
                if (ready) seek(target, false);
                else {
                    position = target;
                    resumePrecisely = true;
                }
                showControls();
            }
        } else if (block != null && manual != null && manual.contains(position)) {
            if (manual.mute()) {
                block.toggleMute(manual);
                checkMarks(SystemClock.uptimeMillis());
            } else skip(manual);
        }
        else if (playing) pause();
        else if (ready) resumePlay();
        else showControls();
    }

    private void seek(int target, boolean user) {
        if (!ready || duration <= 0) return;
        if (user) {
            resumeThrough = 0;
            if (block != null) block.onSeek();
            manual = null;
            undoUntil = 0;
            hud.prompt.setVisibility(View.GONE);
        }
        position = Math.min(Math.max(0, target), duration);
        seekSince = SystemClock.uptimeMillis();
        lastAdvance = seekSince;
        hud.comments.sync(position, false);
        hud.comments.seek(position);
        try {
            if (software != null) software.seek(position);
            else player.seekTo(position);
        }
        catch (IllegalStateException e) { problem("进度跳转失败", true); }
    }

    private final Runnable tick = new Runnable() {
        @Override public void run() {
            if (!ready || (player == null && software == null) || !foreground) return;
            long now = SystemClock.uptimeMillis();
            try {
                if (seekSince == 0) {
                    int value = Math.max(0, software != null ? software.position() : player.getCurrentPosition());
                    if (value != position) lastAdvance = now;
                    position = value;
                }
            } catch (IllegalStateException e) { problem("无法读取播放进度", true); return; }
            if ((playing && now - lastAdvance > 20000) || (seekSince != 0 && now - seekSince > 18000)) {
                problem("视频加载停滞，请重试", true);
                return;
            }
            if (seekSince != 0 && now - seekSince > 900) hud.message("正在跳转…");
            checkMarks(now);
            if (!ready) return;
            hud.comments.sync(position, playing && !waiting && seekSince == 0);
            if (playing && pending < 0 && now >= hideAt) hud.controls.setVisibility(View.GONE);
            updateHud();
            if (playing && now >= saveAt && seekSince == 0) save();
            ui.postDelayed(this, draftPreview != null ? 65 : playing || seekSince > 0 ? 200 : 500);
        }
    };

    private void save() {
        if (video == null || draftPreview != null || !ready || (position <= 0 && !ended)) return;
        boolean finished = ended || (duration > 0 && position >= duration - 3000);
        prefs.save(Preferences.HISTORY, checkpoint(finished ? 0 : position), false);
        saveAt = SystemClock.uptimeMillis() + 15000;
    }

    private Video checkpoint(int ms) {
        if (draftPreview != null) ms = draftPreview.origin;
        return video.progress(ms, block == null ? resumeThrough : block.watchUntil(ms));
    }

    private void showControls() {
        hideAt = SystemClock.uptimeMillis() + 4200;
        hud.controls.setVisibility(View.VISIBLE);
        updateHud();
    }

    private void updateHud() {
        hud.update(video, duration, pending < 0 ? position : pending, quality, playing, pending >= 0, block);
    }

    private final Runnable commitSeek = () -> {
        if (pending < 0) return;
        int at = pending;
        pending = -1;
        seek(at, true);
        showControls();
    };

    private void preview(boolean right, KeyEvent event) {
        if (!ready || duration == 0) { showControls(); return; }
        int step = seekStep(event.getEventTime() - event.getDownTime(), duration);
        long value = pending < 0 ? position : pending;
        pending = (int) Math.max(0, Math.min(duration - 1000L, value + (right ? step : -step)));
        ui.removeCallbacks(commitSeek);
        ui.postDelayed(commitSeek, 500);
        showControls();
    }

    static int seekStep(long held, int duration) {
        if (held < 800) return 10000;
        if (held < 1800) return 20000;
        if (held < 3200) return duration > 1800000 ? 60000 : 30000;
        return duration >= 7200000 ? 180000 : duration >= 3600000 ? 90000 : 45000;
    }

    private boolean seekKey(int key) {
        return key == KeyEvent.KEYCODE_DPAD_LEFT || key == KeyEvent.KEYCODE_DPAD_RIGHT ||
                key == KeyEvent.KEYCODE_MEDIA_REWIND || key == KeyEvent.KEYCODE_MEDIA_FAST_FORWARD;
    }

    @Override public boolean onKeyDown(int key, KeyEvent event) {
        if (draftPreview != null && (ok(key) || back(key) || arrow(key) || seekKey(key) ||
                key == KeyEvent.KEYCODE_MENU || key == KeyEvent.KEYCODE_PROG_RED ||
                key == KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE || key == KeyEvent.KEYCODE_MEDIA_PLAY ||
                key == KeyEvent.KEYCODE_MEDIA_PAUSE)) {
            if (event.getRepeatCount() == 0) finishPreview(true);
            return true;
        }
        if (seekKey(key)) {
            preview(key == KeyEvent.KEYCODE_DPAD_RIGHT || key == KeyEvent.KEYCODE_MEDIA_FAST_FORWARD, event);
            return true;
        }
        if (key == KeyEvent.KEYCODE_PROG_GREEN) {
            if (event.getRepeatCount() == 0 && draftPreview == null) {
                prefs.set("danmaku", prefs.danmaku() ? 0 : 1);
                loadComments();
                tv.note(prefs.danmaku() ? "弹幕已开启" : "弹幕已关闭");
            }
            return true;
        }
        if (key == KeyEvent.KEYCODE_PROG_RED && prefs.sponsor()) {
            if (event.getRepeatCount() == 0 && ready && editor() != null) editor.mark(position);
            return true;
        }
        boolean menuKey = key == KeyEvent.KEYCODE_MENU || key == KeyEvent.KEYCODE_DPAD_UP ||
                key == KeyEvent.KEYCODE_DPAD_DOWN;
        if (ok(key) || menuKey || back(key) || key == KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE ||
                key == KeyEvent.KEYCODE_MEDIA_PLAY || key == KeyEvent.KEYCODE_MEDIA_PAUSE) {
            if (event.getRepeatCount() != 0) return true;
            if (back(key)) navigateBack();
            else if (menuKey) menu();
            else if (ok(key)) toggleOrSkip();
            else if (key == KeyEvent.KEYCODE_MEDIA_PLAY) resumePlay();
            else if (key == KeyEvent.KEYCODE_MEDIA_PAUSE || playing) pause();
            else resumePlay();
            return true;
        }
        return super.onKeyDown(key, event);
    }

    @Override public boolean onKeyUp(int key, KeyEvent event) {
        if (seekKey(key)) {
            ui.removeCallbacks(commitSeek);
            commitSeek.run();
            return true;
        }
        return super.onKeyUp(key, event);
    }

    private void navigateBack() {
        if (draftPreview != null) { finishPreview(true); return; }
        if (pending >= 0) {
            ui.removeCallbacks(commitSeek);
            pending = -1;
            showControls();
        } else if (playing && hud.controls.getVisibility() == View.VISIBLE)
            hud.controls.setVisibility(View.GONE);
        else finish();
    }

    private void menu() { menu(0); }

    private void refreshPanels() {
        if (!foreground || isFinishing()) return;
        Tv.MenuDialog main = playerPanel.get(), marks = marksPanel.get();
        if (main != null && main.isShowing()) main.update(decoderCaption(), playbackOptions(), null);
        if (marks != null && marks.isShowing()) segmentMenu(marksPanelTime, 0);
    }

    private String[] playbackOptions() {
        return new String[]{
                "选集",
                "画质    " + Preferences.QUALITY[prefs.option("quality", 0)],
                "弹幕设置    " + (commentsFailed ? (hud.comments.hasRows() ? "更新失败，已保留" : "加载失败，可重试") :
                        commentsTask != null ? (hud.comments.hasRows() ? "更新中" : "加载中") :
                        prefs.danmaku() ? "开启" : "关闭"),
                "空降助手    " + blockCaption(),
                "重新获取播放地址",
                "解码器    " + SoftwarePlayer.MODES[prefs.option("decoder", 0)],
                "退出播放"
        };
    }

    private String decoderCaption() {
        String decoder = soft ? (bitmap == null ? "兼容软解 · 直出" : "兼容软解 · 画布") : "系统解码";
        return decoder + "    ·    MP4    ·    " + video.bvid;
    }

    private void menu(int selected) {
        if (!foreground || isFinishing()) return;
        if (draftPreview != null) { finishPreview(true); return; }
        int openedAt = position;
        Tv.MenuDialog panel = tv.menu(video.label(), decoderCaption(), playbackOptions(), selected, i -> {
            Runnable back = () -> menu(i);
            switch (i) {
                case 0: parts(); break;
                case 1:
                    tv.menu("画质", "按实际可用的清晰度播放，解码失败时尝试 360P。", Preferences.QUALITY,
                            prefs.option("quality", 0), q -> {
                        prefs.set("quality", q);
                        requested = prefs.qn();
                        loadStream(false);
                    }, back);
                    break;
                case 2:
                    tv.commentsMenu(prefs, () -> hud.comments.configure(prefs.commentStyle()),
                            this::loadComments, back);
                    break;
                case 3: segmentMenu(openedAt, 0); break;
                case 4: loadStream(false); break;
                case 5:
                    tv.menu("解码器", SoftwarePlayer.HELP,
                            SoftwarePlayer.MODES, prefs.option("decoder", 0), mode -> {
                        prefs.set("decoder", mode);
                        loadStream(false);
                    }, back);
                    break;
                default: finish();
            }
        });
        playerPanel = new WeakReference<>(panel);
    }

    private SegmentEditor editor() {
        if (editor == null && ready && duration > 0 && prefs.sponsor()) {
            editor = new SegmentEditor(this, tv, prefs, workers, video, duration, this::loadBlocks,
                    this::startPreview);
        }
        return editor;
    }

    private void segmentMenu(int at, int selected) {
        if (!foreground || isFinishing()) return;
        List<String> labels = new ArrayList<>();
        List<SponsorBlock.Segment> choices = new ArrayList<>();
        labels.add("空降设置");
        boolean enabled = prefs.sponsor();
        if (enabled) labels.add("重新查询片段");
        SegmentEditor drafts = enabled && ready ? editor() : null;
        if (drafts != null) {
            labels.add(drafts.marker(at));
            labels.add(drafts.listLabel());
        }
        int firstMark = labels.size();
        if (block != null && ready) {
            for (SponsorBlock.Segment s : block.marks) {
                if (block.mode(s) == SponsorBlock.OFF || !s.validFor(duration)) continue;
                choices.add(s);
                labels.add(s.name() + "    " + ("full".equals(s.action) ? "全片标记" :
                        Video.time(s.start / 1000) + (s.end > s.start ? " – " + Video.time(s.end / 1000) : "")) +
                        (s.mute() ? "    静音" : ""));
            }
        }
        String subtitle = blockCaption();
        if (keptBlocks) subtitle += "\n" + blockStatus;
        else if (!choices.isEmpty()) subtitle += "    ·    选择片段可观看、跳过或投票";
        String[] rows = labels.toArray(new String[0]);
        Tv.Choice action = i -> {
            Runnable back = () -> segmentMenu(at, i);
            if (i == 0) tv.sponsorMenu(prefs, this::applyBlockRules, back);
            else if (i == 1) loadBlocks();
            else if (drafts != null && i == 2) drafts.mark(at);
            else if (drafts != null && i == 3) drafts.list(at, back);
            else if (i >= firstMark && ready) chooseMark(choices.get(i - firstMark), 0, back);
        };
        Tv.MenuDialog existing = marksPanel.get();
        if (existing != null && existing.isShowing()) {
            existing.update(subtitle, rows, action);
        } else {
            marksPanelTime = at;
            Tv.MenuDialog panel = tv.menu("空降助手", subtitle, rows, selected, action, () -> menu(3));
            marksPanel = new WeakReference<>(panel);
        }
    }

    private void chooseMark(SponsorBlock.Segment mark, int selected, Runnable parent) {
        boolean full = "full".equals(mark.action);
        SegmentEditor editor = editor();
        List<String> options = new ArrayList<>();
        if (mark.skip()) options.add("跳到片段末尾");
        if (!full) options.add("观看此片段");
        int voting = options.size();
        if (editor != null && Community.canVote(mark.id)) {
            options.add("赞成票");
            options.add("反对票");
        }
        if (options.isEmpty()) { tv.note("全片标记仅供参考"); parent.run(); return; }
        tv.menu(mark.name(), full ? "全片标记" : SegmentDraft.time(mark.start),
                options.toArray(new String[0]), selected, i -> {
            if (!ready || block == null || !mark.validFor(duration)) return;
            if (i >= voting && editor != null)
                editor.vote(mark, i == voting ? 1 : 0, () -> chooseMark(mark, i, parent));
            else if (i == 0 && mark.skip()) seek(mark.end, true);
            else {
                seek(mark.start, true);
                block.watchThrough(mark.end);
            }
        }, parent);
    }

    private void parts() {
        if (partsTask != null) return;
        Catalog request = partsTask = new Catalog();
        Video v = video;
        partsDialog = tv.menu("选集", "正在加载…", new String[]{"取消"}, 0, n -> stopParts());
        partsDialog.setOnCancelListener(dialog -> { stopParts(); menu(0); });
        workers.execute(() -> {
            try {
                Catalog.Detail info = request.details(v);
                ui.post(() -> {
                    if (partsTask != request) return;
                    stopParts();
                    String[] list = new String[info.pages.size()];
                    int active = 0;
                    for (int i = 0; i < list.length; i++) {
                        Video item = info.pages.get(i);
                        list[i] = item.label();
                        if (item.cid == v.cid) active = i;
                    }
                    tv.menu("选集", info.video.title, list, active, index -> {
                        Video next = info.pages.get(index);
                        if (next.cid == video.cid) return;
                        save();
                        releaseMedia();
                        cancelExtras();
                        video = next;
                        Video last = prefs.find(Preferences.HISTORY, next.bvid, next.cid);
                        block = null;
                        position = last == null ? 0 : last.position;
                        resumeThrough = last == null ? 0 : last.watchUntil;
                        failed = ended = false;
                        playOnReady = true;
                        startIfNeeded();
                    }, () -> menu(0));
                });
            } catch (Exception | OutOfMemoryError ex) {
                ui.post(() -> {
                    if (partsTask != request) return;
                    stopParts();
                    tv.note(Transport.explain(ex));
                });
            }
        });
    }

    private void stopParts() {
        if (partsTask != null) partsTask.net.cancel();
        partsTask = null;
        if (partsDialog != null) partsDialog.dismiss();
        partsDialog = null;
    }

    private void cancelExtras() {
        if (editor != null) editor.close();
        editor = null;
        stopParts();
        if (skipTask != null) skipTask.net.cancel();
        if (commentsTask != null) commentsTask.cancel();
        skipTask = null;
        commentsTask = null;
    }

    private void releaseMedia() { releaseMedia(false); }

    private void releaseMedia(boolean recovering) {
        if (hud == null) return;
        discardPreview();
        boolean restoreUndo = recovering && block != null && undoUntil > SystemClock.uptimeMillis();
        ui.removeCallbacks(deadline);
        ui.removeCallbacks(expireEnding);
        ui.removeCallbacks(tick);
        ui.removeCallbacks(commitSeek);
        hud.comments.sync(position, false);
        hud.prompt.setVisibility(View.GONE);
        if (source != null) source.net.cancel();
        source = null;
        if (bridge != null) bridge.close();
        bridge = null;
        playingStream = null;
        surface.setKeepScreenOn(false);
        if (software != null) software.release();
        else if (reader != null) reader.close();
        software = null;
        if (bitmap != null) root.removeView(bitmap);
        bitmap = null;
        reader = null;
        MediaPlayer old = player;
        player = null;
        ready = playing = waiting = muted = duck = resumeAfterFocus = false;
        seekSince = 0;
        undoUntil = restoreUndo ? Long.MAX_VALUE : 0;
        manual = null;
        pending = -1;
        if (old != null) old.release();
        if (focus) audio.abandonAudioFocus(this);
        focus = false;
    }

    @Override protected void onPause() {
        if (draftPreview != null) finishPreview(false);
        foreground = false;
        boolean resume = playing || playOnReady;
        pause();
        playOnReady = resume;
        // A prepare callback can otherwise arrive after onPause and be lost
        // when a short-lived overlay resumes us without onStop.
        if ((player != null || software != null || source != null) && !ready) releaseMedia();
        super.onPause();
    }

    @Override protected void onStop() {
        releaseMedia();
        cancelExtras();
        super.onStop();
    }

    @Override protected void onSaveInstanceState(Bundle out) {
        if (video != null) out.putString("video", checkpoint(position).json().toString());
        super.onSaveInstanceState(out);
    }

    @Override protected void onDestroy() {
        releaseMedia();
        cancelExtras();
        if (tv != null) tv.close();
        workers.shutdownNow();
        super.onDestroy();
    }
}
