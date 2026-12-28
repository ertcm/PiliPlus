package com.example.piliplus.tv.legacy;

import android.app.Activity;
import android.content.Intent;
import android.net.Uri;
import android.view.Gravity;
import android.view.View;
import android.widget.FrameLayout;
import android.widget.TextView;
import java.io.IOException;
import java.io.InputStream;
import java.util.List;
import java.util.concurrent.Executor;

final class SubtitleMenu {
    static final int PICK = 517;
    private final Activity host;
    private final Tv tv;
    private final Executor workers;
    private final TextView label;
    private Subtitles cues;
    private Catalog task;
    private Video target, picking;
    private String name = "关闭";
    private int offset;
    private int size = 1;
    private final boolean offline;

    SubtitleMenu(Activity host,Tv tv,Executor workers,PlaybackHud hud,boolean offline) {
        this.offline=offline;
        this.host = host;
        this.tv = tv;
        this.workers = workers;
        label = tv.label("",28,0xffffffff,true);
        label.setTextSize(android.util.TypedValue.COMPLEX_UNIT_PX,tv.px(28));
        label.setGravity(Gravity.CENTER);
        label.setMaxLines(2);
        label.setShadowLayer(tv.px(4),1,1,0xff000000);
        label.setVisibility(View.GONE);
        FrameLayout.LayoutParams params = new FrameLayout.LayoutParams(Tv.FILL,Tv.WRAP,Gravity.BOTTOM);
        params.setMargins(tv.px(68),0,tv.px(68),tv.px(50));
        hud.addView(label,params);
    }

    void sync(int position,boolean controls) {
        if (cues == null) return;
        String text = cues.at((long)position-offset);
        if (!text.contentEquals(label.getText())) label.setText(text);
        label.setVisibility(text.isEmpty() ? View.GONE : View.VISIBLE);
        int margin = tv.px(controls ? 150 : 50);
        FrameLayout.LayoutParams p = (FrameLayout.LayoutParams)label.getLayoutParams();
        if (p.bottomMargin != margin) { p.bottomMargin = margin; label.setLayoutParams(p); }
    }

    void reset(Video video) {
        cancel();
        target = video;
        picking = null;
        cues = null;
        offset = 0;
        name = "关闭";
        label.setText("");
        label.setVisibility(View.GONE);
    }

    private void cancel() {
        if (task != null) task.net.cancel();
        task = null;
    }

    String caption() { return "字幕    " + name; }

    void menu(Runnable back,int selected) {
        String[] sizes = {"小","标准","大","特大"};
        tv.menu("字幕","当前  " + name + "    仅本集生效",
                new String[]{offline?"离线字幕":"在线字幕","选择本地字幕","字幕字号    " + sizes[size],
                        "字幕延迟    " + offset + " ms","关闭字幕",offline?"在线字幕":"离线字幕"},selected,i -> {
            Runnable again = () -> menu(back,i);
            if (i == (offline?5:0)) {
                Video video = target;
                load("正在查询字幕轨道…",c -> c.subtitles(video),tracks -> choose(tracks,again),again);
            } else if(i==(offline?0:5)) {
                Video video=target;
                java.io.File root=new java.io.File(host.getFilesDir(),"offline");
                load("正在读取离线字幕…",c->OfflineSubtitles.labels(Offline.folder(root,video),video.cid),names->{
                    if(names.isEmpty()) { tv.note("本集没有缓存字幕"); again.run(); return; }
                    tv.menu("离线字幕","选择语言",names.toArray(new String[0]),0,n->{
                        String title=names.get(n);
                        load("正在加载字幕…",c->OfflineSubtitles.load(Offline.folder(root,video),video.cid,n,title),
                                result->set(result,title),again);
                    },again);
                },again);
            } else if (i == 1) {
                picking = target;
                try {
                    Intent intent = new Intent(Intent.ACTION_GET_CONTENT).setType("*/*")
                            .addCategory(Intent.CATEGORY_OPENABLE);
                    host.startActivityForResult(Intent.createChooser(intent,"选择 UTF-8 字幕文件"),PICK);
                } catch (RuntimeException e) {
                    picking = null;
                    tv.note("设备没有可用的文件选择器");
                    again.run();
                }
            } else if (i == 2) {
                tv.menu("字幕字号","",sizes,size,n -> {
                    size = n;
                    label.setTextSize(android.util.TypedValue.COMPLEX_UNIT_PX,tv.px(new int[]{22,28,34,40}[n]));
                    again.run();
                },again);
            } else if (i == 3) {
                tv.menu("字幕延迟","正值让字幕更晚出现，当前 " + offset + " ms",
                        new String[]{"提前 0.5 秒","延后 0.5 秒","重置"},1,n -> {
                    offset = n == 2 ? 0 : Math.max(-10000,Math.min(10000,offset+(n==0 ? -500 : 500)));
                    again.run();
                },again);
            } else { reset(target); tv.note("已关闭字幕"); }
        },back);
    }

    private void choose(List<Subtitles.Track> tracks,Runnable back) {
        if (tracks.isEmpty()) {
            tv.menu("在线字幕","当前未获取到可用轨道，可尝试本地字幕。",
                    new String[]{"返回"},0,i -> back.run(),back);
            return;
        }
        String[] labels = new String[tracks.size()];
        for (int i=0;i<labels.length;i++) labels[i]=tracks.get(i).label;
        tv.menu("在线字幕","选择语言",labels,0,i -> {
            Subtitles.Track track = tracks.get(i);
            load("正在下载字幕…",c -> Subtitles.parse(new String(
                    c.net.read(track.url,Subtitles.BYTES,15,false),"UTF-8")),
                    result -> set(result,track.label),back);
        },back);
    }

    void picked(Intent result) {
        if (picking == null || picking != target) return;
        picking = null;
        if (result == null) return;
        Uri uri = result.getData();
        if (uri == null || !"content".equals(uri.getScheme())) {
            tv.note("请通过系统文件选择器授权读取字幕");
            return;
        }
        load("正在解析字幕…",c -> {
            try (InputStream in = host.getContentResolver().openInputStream(uri)) {
                if (in == null) throw new IOException();
                return Subtitles.parse(new String(Transport.bounded(in,Subtitles.BYTES),"UTF-8"));
            }
        },loaded -> set(loaded,"本地字幕"),() -> {});
    }

    private void set(Subtitles subtitles,String name) {
        cues = subtitles;
        this.name = name;
        tv.note("已加载 " + name);
    }

    interface Read<T> { T run(Catalog catalog) throws Exception; }
    interface Done<T> { void accept(T result); }

    private <T> void load(String text,Read<T> read,Done<T> done,Runnable back) {
        cancel();
        Catalog request = task = new Catalog();
        Runnable stop = () -> { if (task == request) { cancel(); back.run(); } };
        Tv.MenuDialog panel = tv.menu("字幕",text,new String[]{"取消"},0,i -> stop.run(),stop);
        workers.execute(() -> {
            try {
                T result = read.run(request);
                host.runOnUiThread(() -> {
                    if (task != request || !panel.isShowing() || host.isFinishing()) return;
                    task = null;
                    panel.dismiss();
                    done.accept(result);
                });
            } catch (Exception | OutOfMemoryError error) {
                host.runOnUiThread(() -> {
                    if (task != request || !panel.isShowing() || host.isFinishing()) return;
                    panel.update(Transport.explain(error),new String[]{"返回"},i -> stop.run());
                });
            }
        });
    }
}
