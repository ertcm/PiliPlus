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
    private boolean directSurfaceUsed, awaitingOutput;
    private SubtitleMenu subtitles;
    private BitmapVideo bitmap;
    private FrameLayout root;
    private PlaybackHud hud;
    private Tv tv;
    private Preferences prefs;
    private AudioManager audio;
    private Video video;
    private MediaPlayer player;
    private SoftwarePlayer software;
    private boolean offline;
    private Offline savedPart;
    private Catalog.Stream playingStream, originalStream;
    private Transport routeProbe;
    private boolean soft;
    private final DecoderRecovery decoderRecovery=new DecoderRecovery();

    private int decoderMode() {
        return decoderRecovery.mode(prefs.option("decoder",0),prefs.sdk);
    }
    private MediaBridge bridge;
    private MediaReader reader;
    private Catalog source, skipTask, partsTask;
    private CommunityEndpoint blockServer;
    private Transport commentsTask;
    private SponsorBlock block;
    private SegmentEditor editor;
    private SegmentPreview draftPreview;
    private Runnable backToEditor;
    private SponsorBlock.Segment manual;
    private String blockStatus, lastFailure;
    private int position, duration, quality, requested, videoW, videoH;
    private int pending = -1, resumeThrough;
    private Account.Login progressOwner;
    private String lastSyncKey;
    private int lastSyncSeconds;
    private long hideAt, undoUntil, saveAt, seekSince, lastAdvance;
    private boolean foreground, hasSurface, ready, playing, waiting, failed, ended, alternate;
    private boolean muted, duck, focus, resumeAfterFocus, playOnReady = true;
    private boolean commentsFailed, resumePrecisely, keptBlocks;
    private long commentsCid;
    private Dialog partsDialog;
    private boolean pendingEnding;
    private Catalog.Detail episodeCache;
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
        desiredRate=prefs.savedRate();
        progressOwner=Account.currentLogin();
        tv = new Tv(this,prefs,true);
        tv.bindBack(this::navigateBack);
        offline=getIntent().getBooleanExtra("offline",false);
        reportOfflineSelection();
        uploads=UploadQueue.decode(state==null?getIntent().getStringExtra("uploads"):state.getString("uploads"));
        if(uploads!=null && !offline && uploads.current.key().equals(video.key())) {
            prefs.queue(uploads);
            if(state!=null) queueOrder=state.getInt("queueOrder",1);
        } else uploads=null;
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
        subtitles = new SubtitleMenu(this,tv,workers,hud,offline);
        subtitles.reset(video);
        hud.setOnClickListener(v -> toggleOrSkip());
        hud.setOnLongClickListener(v -> { menu(); return true; });
        hud.prompt.setOnClickListener(v -> toggleOrSkip());
        // Keep touch listeners without letting Android focus-tint the entire video.
        hud.setFocusable(false);
        hud.prompt.setFocusable(false);
        setContentView(root);
        hud.message("正在获取播放地址…");
    }

    @Override protected void onResume() {
        super.onResume();
        if (video == null) return;
        foreground = true;
        resetViewers();
        if (hasSurface && ready) {
            if (playOnReady && !playing) resumePlay();
            ui.removeCallbacks(tick);
            ui.post(tick);
        } else if (hasSurface) startIfNeeded();
    }

    @Override public void surfaceCreated(SurfaceHolder holder) {
        if(holder!=surface.getHolder()) return;
        hasSurface = true;
        directSurfaceUsed=false;
        if(awaitingOutput) {
            awaitingOutput=false;
            ui.removeCallbacks(deadline);
            if(foreground) prepare();
            else releaseMedia();
        } else if (foreground) startIfNeeded();
    }

    @Override public void surfaceChanged(SurfaceHolder holder, int format, int w, int h) { resize(); }

    @Override public void surfaceDestroyed(SurfaceHolder holder) {
        if(holder!=surface.getHolder()) return;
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

    private long blocksLoadedAt;

    private void startIfNeeded() {
        if (player != null || software != null || source != null || failed || ended) return;
        loadStream(false);
        if(offline) {
            if(skipTask==null && block==null) loadBlocks();
            if(commentsTask==null && (commentsCid!=video.cid || commentsFailed)) loadComments();
            return;
        }
        // A file picker may destroy the Surface without changing the episode.
        if (skipTask == null && (block == null || keptBlocks || blocksLoadedAt == 0 ||
                SystemClock.elapsedRealtime() - blocksLoadedAt >= 60000)) loadBlocks();
        if (commentsTask == null && (commentsCid != video.cid || commentsFailed)) loadComments();
    }

    private void loadStream(boolean second) { loadStream(second,null,-1); }

    private void loadStream(boolean second,Catalog.Stream reuse,int chosen) {
        releaseMedia(second);
        if (!foreground || !hasSurface) return;
        alternate = second;
        if (!second) {
            decoderRecovery.start();
            soft = SoftwarePlayer.preferSoftware(decoderMode());
            lastFailure = null;
        }
        failed = ended = false;
        duration = video.duration * 1000;
        quality = second ? 16 : requested;
        hud.message(offline ? "正在打开离线缓存…" : second ? "正在切换兼容线路 · 360P" : "正在获取播放地址…");
        showControls();
        final Catalog request = source = new Catalog();
        final Video part = video;
        final int qn = quality;
        final int preferred = chosen >= 0 ? chosen : prefs.option("route",0);
        final boolean direct = soft || android.os.Build.VERSION.SDK_INT >= 23;
        workers.execute(() -> {
            try {
                if(offline) {
                    java.io.File rootDir=new java.io.File(getFilesDir(),"offline");
                    Offline saved=Offline.read(Offline.folder(rootDir,part));
                    ui.post(()->{
                        if(source!=request || !foreground || !hasSurface) return;
                        savedPart=saved;
                        quality=saved.quality;
                        originalStream=playingStream=new Catalog.Stream(Collections.emptyList(),quality,saved.bytes,0,0,null,saved.level);
                        if(!soft || allocateReader()) prepare();
                    });
                    return;
                }
                Catalog.Stream original = reuse != null ? reuse : request.playback(part,qn);
                Catalog.Stream result = StreamRoutes.prefer(original,preferred);
                MediaBridge local = direct ? null : new MediaBridge(result);
                ui.post(() -> {
                    if (source != request || !foreground || !hasSurface) {
                        if (local != null) local.close();
                        return;
                    }
                    bridge = local;
                    originalStream = original;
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
            reader = offline ? new MediaReader(savedPart) : new MediaReader(playingStream,prefs.option("readBuffer",0));
            return true;
        } catch (OutOfMemoryError low) {
            problem(Transport.explain(low), false);
            return false;
        }
    }

    private void prepare() {
        try {
            hud.message("正在缓冲视频…");
            // ANativeWindow_lock binds a CPU producer for the life of this surface.
            // Reusing it for MediaPlayer can fail with "already connected" (-22).
            if(directSurfaceUsed) {
                SurfaceView previous=surface;
                previous.getHolder().removeCallback(this);
                hasSurface=false;
                awaitingOutput=true;
                surface=new SurfaceView(this);
                surface.getHolder().addCallback(this);
                root.removeView(previous);
                ui.postDelayed(deadline,20000);
                root.addView(surface,0,new FrameLayout.LayoutParams(FILL,FILL,Gravity.CENTER));
                return;
            }
            if (soft) {
                if (SoftwarePlayer.useCanvas(decoderMode(), android.os.Build.VERSION.SDK_INT)) {
                    bitmap = new BitmapVideo(this);
                    root.addView(bitmap, 1, new FrameLayout.LayoutParams(FILL, FILL, Gravity.CENTER));
                }
                directSurfaceUsed=bitmap==null;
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
                    if (player != p) return;
                    decoderRecovery.error(decoderMode(),extra,reader!=null && reader.failure!=null ||
                            bridge!=null && bridge.failure!=null);
                    problem(extra==-12 ? "系统解码资源不足（-12）" :
                            "系统解码失败（" + what + " / " + extra + "）", true);
                });
                return true;
            });
            if(offline) {
                try(java.io.FileInputStream in=new java.io.FileInputStream(savedPart.file)) {
                    mp.setDataSource(in.getFD());
                }
            } else if (android.os.Build.VERSION.SDK_INT >= 23) MarshmallowSource.install(mp, reader);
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
        configureLoudness();
        appliedRate=100;
        hud.comments.rate(100,position);
        hud.comments.setVisibility(View.VISIBLE);
        duration = playableDuration(duration,playingStream,length);
        shortened = StreamRoutes.shortened(video.duration,playingStream,length)
                || (!offline && playingStream!=null && playingStream.dash==null &&
                StreamRoutes.shortened(video.duration,playingStream.length,duration));
        if (shortened) tv.note("当前播放流短于视频时长，详见菜单中的播放信息");
        refreshPanels();
        restoreWatchThrough();
        hud.message(null);
        boolean precise = resumePrecisely || undoUntil == Long.MAX_VALUE;
        resumePrecisely = false;
        position = resumePosition(position,duration,shortened,precise);
        if (position > 0) seek(position, false);
        if (!ready) return;
        if (playOnReady) resumePlay();
        else showControls();
        ui.removeCallbacks(tick);
        ui.post(tick);
    }

    static int playableDuration(int expected,Catalog.Stream stream,int decoded) {
        if(decoded>0) return decoded;
        if(stream!=null && stream.length>0) return stream.length;
        return expected;
    }

    static int resumePosition(int saved, int duration, boolean clipped, boolean precise) {
        if (saved <= 0 || duration <= 0) return 0;
        if (clipped && saved >= duration - 3000 && saved <= duration + 2000L)
            return Math.max(0,duration - 10000);
        return saved < (precise ? duration : duration - 3000) ? saved : 0;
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

    private boolean stopAtEnd, shortened;
    @Override public void onWindowFocusChanged(boolean focus) {
        super.onWindowFocusChanged(focus);
        if (focus && pendingEnding && foreground && ended && !isFinishing()) {
            ui.post(expireEnding);
        }
    }

    private final Runnable expireEnding = () -> {
        if (!ended || isFinishing()) return;
        pendingEnding = false;
        undoUntil = 0;
        hud.message(shortened ? "当前播放流已结束，已保留进度。可在菜单重新获取播放地址。"
                : "已播完    按确定重播，菜单键选集");
        switch (Episodes.ending(foreground,hasWindowFocus(),stopAtEnd,shortened,playOrder())) {
            case STOP: finish(); break;
            case WAIT_FOCUS: pendingEnding = true; break;
            case REPEAT: toggleOrSkip(); break;
            case NEXT: parts(1,true); break;
            case HOLD: break;
        }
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
        int lastObserved=position;
        ended = true;
        position = duration;
        save(lastObserved);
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
        if (tryOther && foreground && hasSurface && playingStream!=null && playingStream.dash!=null
                && playingStream.dash.fallback!=null) {
            tv.note("双轨播放失败，切换至兼容 MP4");
            loadStream(alternate,playingStream.dash.fallback,-1);
            return;
        }
        if (!offline && tryOther && quality > 16 && !alternate && foreground && hasSurface) {
            lastFailure = reason;
            loadStream(true);
            return;
        }
        releaseMedia();
        failed = true;
        prefs.log.record(LocalLog.Area.PLAY,reason.contains("HTTP ") ?
                new Transport.Failure(reason):null);
        refreshPanels();
        String why = lastFailure == null || reason.equals(lastFailure) ? reason :
                lastFailure + "\n360P 也未能播放 · " + reason;
        hud.message(why + (decoderRecovery.offered ? "\n按确定仅本集改用软解    菜单键设置    返回退出" :
                "\n按确定重试    菜单键设置    返回退出"));
        showControls();
    }

    private int desiredRate=100, appliedRate=100;

    private void applyRate() {
        if(!playing || !ready) return;
        if(desiredRate==appliedRate) {
            if(prefs.option("rememberRate",0)==1 && prefs.savedRate()!=appliedRate)
                prefs.set("savedRate",appliedRate);
            return;
        }
        boolean success=false;
        try {
            if(software!=null) success=software.rate(desiredRate);
            else if(android.os.Build.VERSION.SDK_INT>=23) {
                PlaybackRate.Modern.set(player,desiredRate);
                success=true;
            }
        } catch(RuntimeException | LinkageError ignored) {}
        if(success) {
            appliedRate=desiredRate;
            hud.comments.rate(appliedRate,position);
            if(prefs.option("rememberRate",0)==1) prefs.set("savedRate",appliedRate);
        } else {
            desiredRate=appliedRate;
            tv.note("当前解码器不支持该倍速，保留 "+PlaybackRate.label(appliedRate));
        }
        refreshPanels();
    }

    private void selectRate(int value) {
        desiredRate=value;
        if(ready && playing) applyRate();
        else tv.note("下次开始播放时应用倍速");
    }

    private void speedMenu(Runnable back) {
        if(!soft && prefs.sdk<23) {
            tv.menu("倍速","Android 6 以下的系统解码不支持倍速，兼容软解变速会改变音调。",
                    new String[]{"返回","切换兼容软解并重新加载"},0,i->{
                if(i==0) back.run();
                else { prefs.set("decoder",SoftwarePlayer.compatibleMode(prefs.sdk)); loadStream(false); }
            },back);
            return;
        }
        int count=PlaybackRate.PRESETS.length, selected=count;
        String[] rows=new String[count+2];
        for(int i=0;i<count;i++) {
            rows[i]=PlaybackRate.label(PlaybackRate.PRESETS[i]);
            if(PlaybackRate.PRESETS[i]==desiredRate) selected=i;
        }
        rows[count]="自定义倍速";
        boolean remember=prefs.option("rememberRate",0)==1;
        rows[count+1]="记住倍速    "+(remember?"开":"关");
        tv.menu("倍速",PlaybackRate.label(desiredRate)+(prefs.sdk<23?"    软解变速会改变音调":"    设备不支持时保留当前倍速"),
                rows,selected,i->{
            if(i<count) selectRate(PlaybackRate.PRESETS[i]);
            else if(i==count) customRate(desiredRate,0,back);
            else {
                prefs.set("rememberRate",remember?0:1);
                prefs.set("savedRate",remember?100:appliedRate);
                speedMenu(back);
            }
        },back);
    }

    private void customRate(int value,int selected,Runnable back) {
        int[] steps={0,5,-5,25,-25};
        tv.menu("自定义倍速",PlaybackRate.label(value)+"    可选 0.5 至 2 倍",
                new String[]{"应用","加 0.05","减 0.05","加 0.25","减 0.25"},selected,i->{
            if(i==0) selectRate(value);
            else customRate(PlaybackRate.adjust(value,steps[i]),i,back);
        },()->speedMenu(back));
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
            applyRate();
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

    private float sourceGain=1;
    private void configureLoudness() {
        if(!ready) return;
        int mode=prefs.option("loudMode",0);
        int target=Loudness.TARGETS[prefs.option("loudTarget",1)];
        int limit=Loudness.LIMITS[prefs.option("loudLimit",2)];
        Loudness level=playingStream==null?null:playingStream.level;
        sourceGain=1;
        if(software!=null) {
            float cap=(float)Math.pow(10,limit/20.0);
            software.filter=mode==2?new Loudness.Filter(true,(float)(32768*Math.pow(10,target/20.0)),cap):
                    mode==1 && level!=null?new Loudness.Filter(false,Loudness.gain(level,target,limit),cap):null;
        } else if(mode!=0) sourceGain=Loudness.gain(level,target,0);
        applyVolume();
    }

    private void applyVolume() {
        if (!ready) return;
        float gain = muted ? 0f : sourceGain*(duck ? 0.25f : 1f);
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
        if (blockServer==null || !blockServer.base.equals(prefs.communityService().base) || !anyRule()) {
            loadBlocks();
            return;
        }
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

    private void loadBlocks() { loadBlocks(false); }

    private void loadBlocks(boolean refresh) {
        if (skipTask != null) skipTask.net.cancel();
        skipTask = null;
        keptBlocks = false;
        CommunityEndpoint server=prefs.communityService();
        boolean switched=blockServer!=null && !server.base.equals(blockServer.base);
        blockServer=server;
        boolean enabled=anyRule();
        if (switched || !enabled) {
            SponsorBlock.recent.clear();
            if(switched) {
                resumeThrough=0;
                if(editor!=null) editor.close();
                editor=null;
            } else if (block != null) resumeThrough = block.watchUntil(position);
            block = null;
            manual = null;
            undoUntil = 0;
            muted = false;
            applyVolume();
            hud.prompt.setVisibility(View.GONE);
            blockStatus = enabled ? "正在查询片段" : prefs.sponsor() ? "所有类型均已禁用" : "已关闭";
            updateHud();
            if(!enabled) return;
        }
        // Reopening a video can otherwise miss an early mark while the old
        // device reconnects. Always revalidate, even after an in-memory hit.
        if (prefs.paused()) SponsorBlock.recent.clear();
        else if (!offline && block == null) {
            List<SponsorBlock.Segment> previous = SponsorBlock.recent.get(server.base+"#"+video.key(), SystemClock.elapsedRealtime());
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
                List<SponsorBlock.Segment> result;
                if(offline) {
                    java.io.File folder=Offline.folder(new java.io.File(getFilesDir(),"offline"),part);
                    result=refresh?OfflineExtras.refresh(fetch,Offline.read(folder),server):OfflineExtras.marks(folder,part,server);
                } else result=fetch.segments(part,server);
                ui.post(() -> {
                    if (skipTask != fetch) return;
                    skipTask = null;
                    blocksLoadedAt = SystemClock.elapsedRealtime();
                    if ((!offline || refresh) && !prefs.paused() && prefs.sponsor())
                        SponsorBlock.recent.remember(server.base+"#"+part.key(), result, SystemClock.elapsedRealtime());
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
                    prefs.log.record(LocalLog.Area.COMMUNITY,e);
                    blockStatus = Transport.explain(e);
                    keptBlocks = block != null;
                    refreshPanels();
                    if (keptBlocks && foreground) tv.note("空降助手更新失败，已保留当前片段");
                });
            }
        });
    }

    private List<Comments.Row> originalRows = Collections.emptyList();
    private volatile int filterGeneration;

    private void applyCommentFilter() {
        List<Comments.Row> source = originalRows;
        int generation = ++filterGeneration;
        CommentFilter filter = prefs.filter();
        workers.execute(() -> {
            if (generation != filterGeneration) return;
            List<Comments.Row> rows = filter.apply(source);
            ui.post(() -> {
                if (generation != filterGeneration || source != originalRows || isFinishing()) return;
                hud.comments.show(rows,position);
                refreshPanels();
                updateHud();
            });
        });
    }

    private void loadComments() {
        if (commentsTask != null) commentsTask.cancel();
        commentsTask = null;
        commentsFailed = false;
        Video part=video;
        long cid = part.cid;
        if (!prefs.danmaku() || cid != commentsCid) {
            commentsCid = 0;
            filterGeneration++;
            originalRows = Collections.emptyList();
            hud.comments.show(originalRows, position);
        }
        if (!prefs.danmaku()) return;
        Transport fetch = commentsTask = new Transport();
        boolean light = prefs.light();
        workers.execute(() -> {
            try {
                List<Comments.Row> result = offline
                        ? OfflineComments.read(Offline.folder(new java.io.File(getFilesDir(),"offline"),part),cid)
                        : Comments.load(fetch,cid,light);
                ui.post(() -> {
                    if (commentsTask != fetch) return;
                    commentsTask = null;
                    commentsCid = cid;
                    originalRows = result;
                    applyCommentFilter();
                });
            } catch (Exception | OutOfMemoryError e) {
                ui.post(() -> {
                    if (commentsTask == fetch) {
                        commentsTask = null;
                        commentsFailed = true;
                        prefs.log.record(LocalLog.Area.COMMENTS,e);
                        refreshPanels();
                        if (BuildConfig.DEBUG) android.util.Log.d("LegacyPlayback",
                                "comments " + e.getClass().getSimpleName() + " " + Transport.explain(e));
                        if (foreground) tv.note(hud.comments.hasRows() ? "更新失败，已保留当前弹幕" :
                                offline ? "离线弹幕损坏，请在离线缓存中更新弹幕" : "弹幕暂不可用 · 菜单键可重新加载");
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
            if(failed && decoderRecovery.accept()) {
                resumePrecisely=true;
                tv.note("本集使用兼容软解，下集恢复原解码设置");
            }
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

    private void save() { save(position); }

    private void save(int observed) {
        if (video == null || draftPreview != null || !ready || (position <= 0 && !ended)) return;
        boolean finished = !shortened && (ended || (duration > 0 && position >= duration - 3000));
        prefs.save(Preferences.HISTORY, checkpoint(finished ? 0 : position), false);
        int seconds=ProgressSync.progress(observed,duration,ended,shortened,offline,draftPreview!=null,
                seekSince!=0 || pending>=0 || (waiting && !ended));
        if(seconds!=0 && prefs.syncEnabled(progressOwner) && !prefs.paused() &&
                (seconds!=lastSyncSeconds || !video.key().equals(lastSyncKey))) {
            ProgressSync.offer(progressOwner,prefs,video,seconds);
            lastSyncKey=video.key();
            lastSyncSeconds=seconds;
        }
        saveAt = SystemClock.uptimeMillis() + 15000;
    }

    private Video checkpoint(int ms) {
        if (draftPreview != null) ms = draftPreview.origin;
        return video.progress(ms, block == null ? resumeThrough : block.watchUntil(ms));
    }

    private void showControls() {
        hideAt = SystemClock.uptimeMillis() + Preferences.HIDE_MS[prefs.option("hideMs",1)];
        hud.controls.setVisibility(View.VISIBLE);
        updateHud();
    }

    private void updateHud() {
        subtitles.sync(position,hud.controls.getVisibility() == View.VISIBLE);
        hud.update(video, duration, pending < 0 ? position : pending, quality, playing, pending >= 0, block,
                failed ? (decoderRecovery.offered ? "确定改用软解" : "确定重试") : null);
    }

    private final Runnable commitSeek = () -> {
        if (pending < 0) return;
        int at = pending;
        pending = -1;
        seek(at, true);
        showControls();
    };

    private final SeekRepeat seekRepeat=new SeekRepeat();

    static final class SeekRepeat {
        private long down=-1;
        private int bucket;
        private boolean forward;

        boolean accept(long start,long now,boolean right,boolean initial) {
            if(initial || down!=start || forward!=right) {
                down=start;
                forward=right;
                bucket=0;
                return true;
            }
            // Android TV remotes repeat at different rates. Apply at most one
            // step per 200 ms slot, without replaying missed events after a stall.
            int current=(int)(Math.max(0,now-start-200)/200);
            if(current<=bucket) return false;
            bucket=current;
            return true;
        }
    }

    private void preview(boolean right, KeyEvent event) {
        if (!ready || duration == 0) { showControls(); return; }
        if(!seekRepeat.accept(event.getDownTime(),event.getEventTime(),right,event.getRepeatCount()==0)) return;
        int step = seekStep(event.getEventTime() - event.getDownTime(), duration,
                Preferences.SEEK_SECONDS[prefs.option("seekSeconds",1)],prefs.option("accelerate",1) == 1);
        long value = pending < 0 ? position : pending;
        pending = (int) Math.max(0, Math.min(duration - 1000L, value + (right ? step : -step)));
        ui.removeCallbacks(commitSeek);
        ui.postDelayed(commitSeek, 500);
        showControls();
    }

    static int seekStep(long held,int duration,int seconds,boolean accelerate) {
        int base = seconds * 1000;
        if (!accelerate || held < 800) return base;
        return Math.min(300000,seekStep(held,duration)*seconds/10);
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
        if (Tv.systemBack(key)) return super.onKeyDown(key, event);
        if (draftPreview != null && (ok(key) || back(key) || arrow(key) || seekKey(key) ||
                key == KeyEvent.KEYCODE_MENU || key == KeyEvent.KEYCODE_PROG_RED ||
                key == KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE || key == KeyEvent.KEYCODE_MEDIA_PLAY ||
                key == KeyEvent.KEYCODE_MEDIA_PAUSE)) {
            if (event.getRepeatCount() == 0) finishPreview(true);
            return true;
        }
        if (key == KeyEvent.KEYCODE_MEDIA_NEXT || key == KeyEvent.KEYCODE_MEDIA_PREVIOUS) {
            if (draftPreview == null && event.getRepeatCount() == 0)
                parts(key == KeyEvent.KEYCODE_MEDIA_NEXT ? 1 : -1, false);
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
        if (key == KeyEvent.KEYCODE_DPAD_UP || key == KeyEvent.KEYCODE_DPAD_DOWN) {
            if (event.getRepeatCount() != 0) return true;
            switch (prefs.option("upDown",0)) {
                case 1: parts(); break;
                case 2: parts(key == KeyEvent.KEYCODE_DPAD_UP ? -1 : 1,false); break;
                case 3: showControls(); break;
                default: menu();
            }
            return true;
        }
        boolean menuKey = key == KeyEvent.KEYCODE_MENU;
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
        if (Tv.systemBack(key)) return super.onKeyUp(key, event);
        if (back(key)) return true;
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

    private Catalog viewerTask;
    private boolean viewersEnabled;
    private final Runnable refreshViewers = this::queryViewers;

    private void stopViewers() {
        ui.removeCallbacks(refreshViewers);
        if (viewerTask != null) viewerTask.net.cancel();
        viewerTask = null;
    }

    private void resetViewers() {
        if(offline) return;
        stopViewers();
        hud.viewers("");
        viewersEnabled = prefs.option("viewerCount",0) == 1;
        if (viewersEnabled && foreground) ui.postDelayed(refreshViewers,1200);
    }

    private void queryViewers() {
        if (!foreground || !viewersEnabled || isFinishing()) return;
        Video target = video;
        Catalog request = viewerTask = new Catalog();
        workers.execute(() -> {
            String value;
            try { value = request.online(target); }
            catch (Exception e) { value = ""; }
            String total = value;
            ui.post(() -> {
                if (viewerTask != request || !foreground || video != target) return;
                viewerTask = null;
                hud.viewers(total);
                ui.postDelayed(refreshViewers,60000);
            });
        });
    }

    private long stopAt;
    private final Runnable sleep = () -> { if (!isFinishing()) finish(); };

    private String sleepLabel() {
        if (stopAtEnd) return "播完本集关闭";
        return stopAt == 0 ? "关闭" : Math.max(1,(stopAt-SystemClock.uptimeMillis()+59999)/60000) + " 分钟";
    }

    private void sleepMenu(Runnable back) {
        int[] minutes = {0,0,15,30,45,60,90,120};
        tv.menu("定时关闭", "到时退出播放器，返回首页。播完本集关闭优先于自动连播。",
                new String[]{"取消定时","播完本集关闭","15 分钟","30 分钟","45 分钟","60 分钟","90 分钟","120 分钟"},
                stopAtEnd ? 1 : 0,i -> {
            ui.removeCallbacks(sleep);
            stopAtEnd = i == 1;
            stopAt = minutes[i] == 0 ? 0 : SystemClock.uptimeMillis()+minutes[i]*60000L;
            if (stopAt > 0) ui.postAtTime(sleep,stopAt);
            if (stopAtEnd && ended) finish(); else back.run();
        },back);
    }

    private void commentList(Runnable back) {
        java.util.List<Comments.Row> rows = hud.comments.rows();
        if (rows.isEmpty()) {
            tv.menu("弹幕列表", !prefs.danmaku() ? "请先开启弹幕" :
                    commentsTask != null ? "弹幕加载中" : originalRows.isEmpty() ? "暂无弹幕" : "全部弹幕已被屏蔽",new String[]{"返回"},0,i -> back.run(),back);
            return;
        }
        commentPage(rows, PlaybackStats.nearest(rows,position),back);
    }

    private void commentPage(java.util.List<Comments.Row> rows, int index, Runnable back) {
        int start = index/100*100, end = Math.min(rows.size(),start+100);
        String[] labels = new String[end-start+(start>0 ? 1 : 0)+(end<rows.size() ? 1 : 0)];
        for (int n = start; n < end; n++) {
            Comments.Row row = rows.get(n);
            labels[n-start] = Video.time(row.start/1000) + "    " + row.body;
        }
        if (end < rows.size()) labels[end-start] = "下一页";
        if (start > 0) labels[labels.length-1] = "上一页";
        tv.menu("弹幕列表", "第 " + (start/100+1) + " 页，共 " + rows.size() + " 条    按确定跳转到弹幕时间",
                labels,index-start,i -> {
            if (i < end-start) {
                if (ready && rows == hud.comments.rows()) { seek(rows.get(start+i).start,true); showControls(); }
                else tv.note("播放状态已变化，请重新打开弹幕列表");
            } else if (end < rows.size() && i == end-start) commentPage(rows,end,back);
            else commentPage(rows,start-1,back);
        },back);
    }

    private void menu() { menu(0); }

    private void refreshPanels() {
        if (!foreground || isFinishing()) return;
        Tv.MenuDialog main = playerPanel.get(), marks = marksPanel.get();
        if (main != null && main.isShowing()) main.update(decoderCaption(), playbackOptions(), null);
        if (marks != null && marks.isShowing()) segmentMenu(marksPanelTime, 0);
    }

    private Catalog summaryTask;
    private Dialog summaryPanel;
    private VideoSummary cachedSummary;
    private Account.Login summaryOwner;
    private void closeSummary() {
        if(summaryTask!=null) summaryTask.net.cancel();
        summaryTask=null;
        if(summaryPanel!=null) summaryPanel.dismiss();
        summaryPanel=null;
    }

    private void summary(Runnable back) {
        if(!canCheckAlbum() || !foreground || isFinishing()) return;
        Video selected=video;
        Account.Login owner=Account.currentLogin();
        if(cachedSummary!=null && owner==summaryOwner) {
            readSummary(selected,cachedSummary,back);
            return;
        }
        Catalog task=summaryTask=new Catalog();
        Runnable cancel=()->{ closeSummary(); back.run(); };
        summaryPanel=tv.menu("AI 总结","正在获取当前分 P 的总结…",new String[]{"返回"},0,i->cancel.run(),cancel);
        Catalog.Detail cached=episodeCache;
        int length=duration;
        workers.execute(()->{
            try {
                Catalog.Detail info=cached!=null && selected.bvid.equals(cached.video.bvid)?cached:task.details(selected);
                VideoSummary result=VideoSummary.load(task,selected,info.mid,length);
                ui.post(()->{
                    if(summaryTask!=task) return;
                    closeSummary();
                    if(!foreground || isFinishing() || video!=selected || owner!=Account.currentLogin()) return;
                    episodeCache=info;
                    summaryOwner=owner;
                    cachedSummary=result;
                    readSummary(selected,result,back);
                });
            } catch(Exception | OutOfMemoryError e) {
                ui.post(()->{
                    if(summaryTask!=task) return;
                    closeSummary();
                    if(!foreground || isFinishing() || video!=selected) return;
                    summaryPanel=tv.menu("AI 总结",Transport.explain(e),new String[]{"返回","重试"},0,k->{
                        if(k==0) back.run(); else summary(back);
                    },back);
                });
            }
        });
    }

    private void readSummary(Video selected,VideoSummary result,Runnable back) {
        if(video!=selected || !foreground || isFinishing()) return;
        Runnable chapters=()->{
            String[] labels=new String[result.points.size()];
            for(int i=0;i<labels.length;i++) labels[i]=result.points.get(i).label;
            summaryPanel=tv.menu("分段跳转",selected.label(),labels,result.current(position),i->{
                int target=result.points.get(i).ms;
                if(video==selected && ready && foreground && target<duration) {
                    seek(target,true);
                    showControls();
                } else tv.note("当前播放状态无法跳转");
            },()->readSummary(selected,result,back));
        };
        summaryPanel=tv.reader("AI 总结    ·    由 AI 生成，仅供参考",result.text,null,
                result.points.isEmpty()?null:chapters,back);
    }

    private SubscriptionMenu subscription;
    private boolean canCheckAlbum() { return !offline && video.episodeId==0; }

    private String[] playbackOptions() {
        String[] options=new String[]{
                "选集",
                offline ? "缓存信息    离线文件" : "画质    " + Preferences.QUALITY[prefs.option("quality", 0)],
                "弹幕设置    " + (commentsFailed ? (hud.comments.hasRows() ? "更新失败，已保留" : "加载失败，可重试") :
                        commentsTask != null ? (hud.comments.hasRows() ? "更新中" : "加载中") :
                        prefs.danmaku() ? "开启" : "关闭"),
                "空降助手    " + blockCaption(),
                offline ? "重新打开离线文件" : "重新获取播放地址",
                "解码器    " + SoftwarePlayer.MODES[decoderMode()]+(decoderRecovery.temporary?" · 仅本集":""),
                "倍速    "+PlaybackRate.label(desiredRate),
                "上一集", "下一集", "播完自动下一集    "+(advances()?"开":"关"),
                "播放顺序    " + Preferences.ORDER[playOrder()],
                "播放界面", "弹幕列表", "定时关闭    " + sleepLabel(), subtitles.caption(), "遥控器", "播放 CDN 与测速", "播放信息", "音量均衡", "订阅合集 / 取消订阅", "AI 总结", "退出播放"
        };
        if(canCheckAlbum()) return options;
        options[19]="退出播放";
        if(offline) {
            // Keep the first sixteen positions stable, including the segment editor's return target.
            System.arraycopy(options,17,options,16,3);
            return java.util.Arrays.copyOf(options,19);
        }
        return java.util.Arrays.copyOf(options,20);
    }

    private String decoderCaption() {
        String decoder = soft ? (bitmap == null ? "兼容软解 · 直出" : "兼容软解 · 画布") : "系统解码";
        return decoder + (playingStream!=null && playingStream.dash!=null ? "    ·    DASH    ·    " : "    ·    MP4    ·    ") + video.bvid;
    }

    private void menu(int selected) {
        if (!foreground || isFinishing()) return;
        if (draftPreview != null) { finishPreview(true); return; }
        int openedAt = position;
        Tv.MenuDialog panel = tv.menu(video.label(), decoderCaption(), playbackOptions(), selected, i -> {
            Runnable back = () -> menu(i);
            switch (offline && i>=16 ? i+1 : i) {
                case 0: parts(); break;
                case 1:
                    if(offline) { cacheInfo(back); break; }
                    tv.menu("画质", "按实际可用的清晰度播放，解码失败时尝试 360P。", Preferences.QUALITY,
                            prefs.option("quality", 0), q -> {
                        prefs.set("quality", q);
                        requested = prefs.qn();
                        loadStream(false);
                    }, back);
                    break;
                case 2:
                    tv.commentsMenu(prefs, () -> hud.comments.configure(prefs.commentStyle()),
                            this::loadComments, this::applyCommentFilter, back);
                    break;
                case 3: segmentMenu(openedAt, 0); break;
                case 4: loadStream(false); break;
                case 5:
                    tv.menu("解码器", SoftwarePlayer.HELP,
                            SoftwarePlayer.MODES, decoderMode(), mode -> {
                        decoderRecovery.reset();
                        prefs.set("decoder", mode);
                        loadStream(false);
                    }, back);
                    break;
                case 6: speedMenu(back); break;
                case 7: parts(-1, false); break;
                case 8: parts(1, false); break;
                case 9: setOrder(advances() ? 0 : 1); back.run(); break;
                case 10:
                    tv.menu("播放顺序", "先播放分 P，再切换合集视频", Preferences.ORDER,
                            playOrder(), mode -> { setOrder(mode); back.run(); }, back);
                    break;
                case 11:
                    tv.playbackDisplay(prefs, () -> {
                        hud.configure(prefs);
                        configureLoudness();
                        if (viewersEnabled != (prefs.option("viewerCount",0) == 1)) resetViewers();
                        updateHud();
                    },back,0);
                    break;
                case 12: commentList(back); break;
                case 13: sleepMenu(back); break;
                case 14: subtitles.menu(back,0); break;
                case 15: tv.remote(prefs,0,back); break;
                case 16: routes(back); break;
                case 17: playbackInfo(back); break;
                case 18:
                    String status=playingStream==null || playingStream.level==null?"本集未提供响度数据":
                            "本集响度 "+playingStream.level.integrated+" LUFS";
                    tv.loudness(prefs,this::configureLoudness,back,0,status+
                            (software==null?"    系统解码仅按片源衰减":"    兼容软解可动态均衡"));
                    break;
                case 20: summary(back); break;
                case 19:
                    Account.Login who=Account.currentLogin();
                    if(!canCheckAlbum()) { finish(); break; }
                    else if(who==null) { tv.note("请先到设置扫码登录"); back.run(); }
                    else {
                        if(subscription!=null) subscription.close();
                        subscription=new SubscriptionMenu(this,tv,workers,who);
                        subscription.check(video,episodeCache,back);
                    }
                    break;
                default: finish();
            }
        });
        playerPanel = new WeakReference<>(panel);
    }

    private SegmentEditor editor() {
        long owner=Account.localOwner();
        if(editor!=null && !editor.current()) {
            editor.close();
            editor=null;
        }
        if(owner<0) return null;
        if (editor == null && ready && duration > 0 && prefs.sponsor()) {
            editor = new SegmentEditor(this, tv, prefs, workers, video, duration, ()->loadBlocks(true),
                    this::startPreview,owner);
        }
        return editor;
    }

    private void segmentMenu(int at, int selected) {
        if (!foreground || isFinishing()) return;
        List<String> labels = new ArrayList<>();
        List<SponsorBlock.Segment> choices = new ArrayList<>();
        labels.add("空降设置");
        boolean enabled = prefs.sponsor();
        if (enabled) labels.add(offline?"联网更新片段":"重新查询片段");
        SegmentEditor drafts = enabled && ready ? editor() : null;
        if (drafts != null) {
            labels.add(drafts.marker(at));
            labels.add(drafts.listLabel());
            if (!offline && !shortened && video.cid>0 && video.bvid.matches("BV[A-Za-z0-9]{10}"))
                labels.add("搬运视频同步    YouTube");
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
            else if (i == 1) loadBlocks(true);
            else if (drafts != null && i == 2) drafts.mark(at);
            else if (drafts != null && i == 3) drafts.list(at, back);
            else if (drafts != null && i == 4 && firstMark == 5) drafts.sync(back);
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

    private void reportOfflineSelection() {
        if(offline) setResult(RESULT_OK,new android.content.Intent().putExtra("offlineKey",video.key()));
    }

    private void switchTo(Video next) {
        if (!foreground || isFinishing()) return;
        save();
        releaseMedia();
        cancelExtras();
        if (!video.bvid.equals(next.bvid) && next.episodeId == 0) episodeCache = null;
        video = next;
        reportOfflineSelection();
        decoderRecovery.reset();
        lastSyncKey=null;
        blocksLoadedAt = 0;
        subtitles.reset(next);
        stopAtEnd = false;
        resetViewers();
        Video last = prefs.find(Preferences.HISTORY, next.bvid, next.cid);
        block = null;
        position = last == null ? 0 : last.position;
        resumeThrough = last == null ? 0 : last.watchUntil;
        failed = ended = false;
        playOnReady = true;
        startIfNeeded();
    }

    private UploadQueue uploads;
    private int queueOrder=1;
    private int playOrder() { return uploads==null?prefs.order():queueOrder; }
    private boolean advances() { return playOrder()==1 || playOrder()==3; }
    private void setOrder(int mode) {
        if(uploads==null) prefs.set("order",mode); else queueOrder=mode;
    }

    private void pickUpload(UploadQueue queue,Video next,int delta,boolean automatic,boolean loop) {
        Catalog task=partsTask=new Catalog();
        Video before=video;
        if(!automatic) {
            partsDialog=tv.menu("投稿播放队列","正在读取投稿…",new String[]{"取消"},0,i->stopParts());
            partsDialog.setOnCancelListener(dialog->stopParts());
        }
        workers.execute(()->{
            try {
                int page=queue.page;
                List<Video> list=queue.items;
                boolean more=queue.more;
                Video target=next;
                if(target==null) {
                    page+=delta;
                    if(page<1 || (delta>0 && !more)) page=loop && delta>0?1:0;
                    list=page>0?task.uploads(queue.mid,page,queue.order):java.util.Collections.emptyList();
                    more=task.moreUploads;
                    for(int i=0;i<list.size();i++) {
                        Video row=list.get(delta<0?list.size()-1-i:i);
                        if(page==1 && loop || !row.bvid.equals(before.bvid)) { target=row; break; }
                    }
                    if(target==null && loop && delta>0 && page>1) {
                        page=1;
                        list=task.uploads(queue.mid,1,queue.order);
                        more=task.moreUploads;
                        if(!list.isEmpty()) target=list.get(0);
                    }
                    if(target==null) throw new Transport.Failure(delta<0?"已是第一条投稿":"已是最后一条投稿");
                }
                Catalog.Detail data=task.details(target);
                Video part=data.pages.get(delta<0?data.pages.size()-1:0);
                UploadQueue resolved=new UploadQueue(queue.mid,queue.order,page,list,part,more);
                ui.post(()->{
                    if(partsTask!=task) return;
                    stopParts();
                    if(video!=before || !foreground || isFinishing()) return;
                    if(automatic && (!ended || !advances())) return;
                    if(automatic && !hasWindowFocus()) { pendingEnding=true; return; }
                    uploads=resolved;
                    prefs.queue(resolved);
                    switchTo(part);
                    episodeCache=data;
                });
            } catch(Exception | OutOfMemoryError e) {
                ui.post(()->{
                    if(partsTask!=task) return;
                    stopParts();
                    tv.note(Transport.explain(e));
                });
            }
        });
    }

    private void parts() { parts(0, false); }

    private void parts(int delta, boolean automatic) {
        if (partsTask != null) return;
        Catalog request = partsTask = new Catalog();
        Video v = video;
        UploadQueue queue=uploads;
        Catalog.Detail cached = episodeCache;
        boolean loop = playOrder() == 3;
        if (!automatic) {
            partsDialog = tv.menu("选集", "正在加载…", new String[]{"取消"}, 0, n -> stopParts());
            partsDialog.setOnCancelListener(dialog -> { stopParts(); menu(0); });
        }
        workers.execute(() -> {
            try {
                Catalog.Detail info;
                if(offline) {
                    List<Video> saved=OfflineExtras.queue(Offline.list(new java.io.File(getFilesDir(),"offline")),v);
                    info=new Catalog.Detail(v,saved,saved,"",0);
                } else info = cached != null ? cached : request.details(v);
                if(queue!=null) {
                    List<Video> rows=queue.expand(info.pages);
                    int index=Episodes.index(rows,v);
                    int pick=Episodes.target(index,rows.size(),delta,false);
                    Catalog.Detail loaded=info;
                    ui.post(()->{
                        if(partsTask!=request) return;
                        stopParts();
                        if(video!=v || !foreground || isFinishing()) return;
                        if(index<0) { tv.note("当前分 P 已失效"); return; }
                        episodeCache=loaded;
                        if(automatic && (!ended || !advances())) return;
                        if(automatic && !hasWindowFocus()) { pendingEnding=true; return; }
                        if(delta!=0) {
                            Video next=pick<0?null:rows.get(pick);
                            if(next!=null && next.bvid.equals(v.bvid)) {
                                uploads=queue.at(next);
                                prefs.queue(uploads);
                                switchTo(next);
                            } else pickUpload(queue,next,delta,automatic,loop);
                            return;
                        }
                        String[] labels=new String[rows.size()];
                        for(int i=0;i<labels.length;i++) labels[i]=rows.get(i).label();
                        tv.menu("投稿播放队列 · 第 "+queue.page+" 页",v.title,labels,index,k->{
                            if(k==index) return;
                            Video next=rows.get(k);
                            if(!next.bvid.equals(v.bvid)) pickUpload(queue,next,1,false,false);
                            else {
                                uploads=queue.at(next);
                                prefs.queue(uploads);
                                switchTo(next);
                            }
                        },()->menu(0));
                    });
                    return;
                }
                int active = Episodes.index(info.episodes,v);
                int target = Episodes.target(active,info.episodes.size(),delta,loop);
                Video candidate = target < 0 ? null : info.episodes.get(target);
                Catalog.Detail previous = !offline && candidate != null && Episodes.previousPartNeeded(v,candidate,delta)
                        ? request.details(candidate) : null;
                ui.post(() -> {
                    if (partsTask != request) return;
                    stopParts();
                    if (video != v || !foreground || isFinishing()) return;
                    episodeCache = info;
                    if (delta != 0) {
                        if (automatic && (!ended || !advances())) return;
                        if (automatic && !hasWindowFocus()) { pendingEnding = true; return; }
                        if (previous != null) {
                            switchTo(Episodes.lastPart(candidate,previous.pages));
                            episodeCache = previous;
                        } else if (candidate != null) switchTo(candidate);
                        else if (!automatic) tv.note(delta > 0 ? "已是最后一集" : "已是第一集");
                        else if (info.episodes.size() == 1 && playOrder() == 3) toggleOrSkip();
                        return;
                    }
                    String[] list = new String[info.episodes.size()];
                    if(list.length==0) { tv.note("没有可播放的分集"); return; }
                    for (int i = 0; i < list.length; i++) {
                        Video row=info.episodes.get(i);
                        list[i]=offline && !row.part.isEmpty() && !row.part.equals(row.title)
                                ? row.title+"    "+row.label() : row.label();
                    }
                    tv.menu("选集", v.title, list, Math.max(active, 0), index -> {
                        Video next = info.episodes.get(index);
                        if (next.key().equals(video.key())) return;
                        switchTo(next);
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

    private void cacheInfo(Runnable back) {
        Offline item=savedPart;
        if(item==null || !item.video.key().equals(video.key())) {
            tv.note("正在打开离线文件");
            back.run();
            return;
        }
        List<String> rows=new ArrayList<>();
        if(item.album!=null) rows.add("合集    "+item.album.title+"    第 "+item.album.order+" 集");
        rows.add("视频    "+item.bytes/1024+" KB    画质 QN "+item.quality);
        rows.add("弹幕    "+(item.commentBytes==0?"未缓存":item.commentBytes+" 字节"));
        rows.add("字幕    "+(item.subtitleBytes==0?"未缓存":item.subtitleBytes+" 字节"));
        rows.add("空降助手    "+blockCaption());
        rows.add("音量均衡    "+(item.level==null?"无片源响度数据":item.level.integrated+" LUFS"));
        tv.menu("缓存信息",video.title+"\n返回离线缓存列表可更新附加内容",rows.toArray(new String[0]),
                0,i->back.run(),back);
    }

    private void playbackInfo(Runnable back) {
        Catalog.Stream stream = playingStream;
        int route = offline ? -1 : activeRoute();
        String host = offline ? "离线缓存" : route < 0 ? "暂无" : originalStream.urls.get(route).host();
        String[] rows = {
            "画面    " + videoW + " × " + videoH + "    ·    " + quality + " (QN)",
            "本集时长    " + Video.time(stream != null && stream.partMs > 0 ? (int)Math.round(stream.partMs/1000.0) : video.duration),
            offline ? "分 P    "+video.page : "接口流时长    " + (stream == null || stream.length <= 0 ? "未知" : Video.time(stream.length/1000)),
            "可播放时长    " + Video.time(duration/1000),
            "文件大小    " + (stream == null || stream.bytes <= 0 ? "未知" : stream.bytes/1024+" KB"),
            (offline ? "来源    " : "CDN    ") + host
        };
        tv.menu("播放信息", decoderCaption() + (shortened ? "\n当前播放流较短，片尾不会自动切集。" : ""),
                rows,0,i -> back.run(),back);
    }

    private void stopProbe() {
        if (routeProbe != null) routeProbe.cancel();
        routeProbe = null;
    }

    private int activeRoute() {
        int index = reader != null ? reader.currentRoute() : bridge != null ? bridge.currentRoute() : 0;
        if (playingStream == null || originalStream == null || index < 0 || index >= playingStream.urls.size()) return -1;
        return originalStream.urls.indexOf(playingStream.urls.get(index));
    }

    private void routes(Runnable back) {
        Catalog.Stream stream = originalStream;
        if(offline) { tv.note("正在播放离线缓存"); back.run(); return; }
        if (stream == null || playingStream == null || !ready) {
            tv.menu("播放 CDN","请在视频准备完成后查看线路",new String[]{"返回"},0,n -> back.run(),back);
            return;
        }
        int active = activeRoute();
        String[] rows = new String[stream.urls.size()+1];
        rows[0] = "测试全部线路";
        for (int i = 0; i < stream.urls.size(); i++)
            rows[i+1] = (active == i ? "当前 · " : "") + (i == 0 ? "主线" : "备用 " + i) +
                    "    " + stream.urls.get(i).host();
        tv.menu("播放 CDN","选择线路仅切换当前播放流，连接失败仍可回退。",rows,0,i -> {
            if (playingStream == null || stream != originalStream || !ready) { tv.note("播放状态已变化"); return; }
            if (i == 0) probeRoutes(stream,back);
            else if (activeRoute() != i-1) {
                resumePrecisely = true;
                loadStream(alternate,stream,i-1);
            }
        },back);
    }

    private void probeRoutes(Catalog.Stream stream,Runnable back) {
        stopProbe();
        Transport probe = routeProbe = new Transport();
        Runnable stop = () -> { stopProbe(); routes(back); };
        String[] labels = new String[stream.urls.size()];
        java.util.Arrays.fill(labels,"等待检测…");
        String hint = "每条线路读取最多 64 KB，含连接耗时。返回停止检测。";
        Tv.MenuDialog panel = tv.menu("线路测速",hint,labels.clone(),0,n -> stop.run(),stop);
        workers.execute(() -> {
            for (int i=0; i<labels.length && !probe.closed(); i++) {
                String result = StreamRoutes.probe(probe,stream,i);
                labels[i] = (i == 0 ? "主线" : "备用 " + i) + "    " + result;
                String[] snapshot = labels.clone();
                ui.post(() -> {
                    if (probe == routeProbe && panel.isShowing()) panel.update(hint,snapshot,null);
                });
            }
        });
    }

    private void cancelExtras() {
        closeSummary();
        cachedSummary=null;
        summaryOwner=null;
        if(subscription!=null) subscription.close();
        subscription=null;
        stopProbe();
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
        awaitingOutput=false;
        discardPreview();
        boolean restoreUndo = recovering && block != null && undoUntil > SystemClock.uptimeMillis();
        ui.removeCallbacks(deadline);
        pendingEnding = false;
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
        hud.comments.setVisibility(View.INVISIBLE);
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
        stopViewers();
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
        if(uploads!=null) {
            out.putString("uploads",uploads.encode());
            out.putInt("queueOrder",queueOrder);
        }
        super.onSaveInstanceState(out);
    }

    @Override protected void onActivityResult(int code,int status,android.content.Intent data) {
        super.onActivityResult(code,status,data);
        if (code == SubtitleMenu.PICK && subtitles != null)
            subtitles.picked(status == RESULT_OK ? data : null);
    }

    @Override protected void onDestroy() {
        if (subtitles != null) subtitles.reset(null);
        releaseMedia();
        cancelExtras();
        filterGeneration++;
        ui.removeCallbacks(sleep);
        stopViewers();
        if (tv != null) tv.close();
        workers.shutdownNow();
        super.onDestroy();
    }
}
