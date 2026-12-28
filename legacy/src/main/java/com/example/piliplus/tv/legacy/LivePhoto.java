package com.example.piliplus.tv.legacy;

import android.app.Activity;
import android.app.Dialog;
import android.view.*;
import android.widget.*;
import java.io.*;
import java.util.List;
import java.util.concurrent.*;
import okhttp3.*;

class LivePhoto {
    static final int LIMIT=12*1024*1024;
    private final Activity host;
    private final Tv tv;
    private final List<String> urls;
    private final ExecutorService worker=Executors.newSingleThreadExecutor();
    private final Dialog box;
    private final FrameLayout frame;
    private final TextView hint;
    private VideoView player;
    private File file;
    private Transport task;
    private int index;
    private Runnable timeout;

    LivePhoto(Activity host,Tv tv,List<String> urls) {
        this.host=host; this.tv=tv; this.urls=urls;
        box=new Dialog(host);
        box.requestWindowFeature(Window.FEATURE_NO_TITLE);
        box.getWindow().clearFlags(WindowManager.LayoutParams.FLAG_DIM_BEHIND);
        LinearLayout layout=tv.line(true);
        layout.setBackgroundColor(0xff000000);
        frame=new FrameLayout(host);
        layout.addView(frame,Tv.flex(true));
        hint=tv.label("",20,0xffffffff,false);
        hint.setGravity(Gravity.CENTER);
        layout.addView(hint,Tv.FILL,tv.px(54));
        box.setContentView(layout);
    }

    static String source(String value) {
        try {
            HttpUrl url=Transport.checked(value);
            String h=url.host();
            return Transport.mediaHost(url) || h.endsWith(".hdslb.com") || h.endsWith(".biliimg.com")
                    ?url.toString():null;
        } catch(IOException invalid) { return null; }
    }

    static void copy(InputStream input,OutputStream out,int limit) throws IOException {
        DataInputStream stream=new DataInputStream(input);
        byte[] buffer=new byte[16384];
        stream.readFully(buffer,0,12);
        if(buffer[4]!='f'||buffer[5]!='t'||buffer[6]!='y'||buffer[7]!='p'||limit<12)
            throw new IOException();
        out.write(buffer,0,12);
        int total=12;
        for(int n;(n=stream.read(buffer))!=-1;) {
            if(n>limit-total) throw new IOException();
            out.write(buffer,0,n);
            total+=n;
        }
        if(total==12) throw new IOException();
    }

    void open() {
        box.setOnKeyListener((d,key,event)->{
            boolean left=key==KeyEvent.KEYCODE_DPAD_LEFT,right=key==KeyEvent.KEYCODE_DPAD_RIGHT;
            if(!left && !right && !Tv.ok(key)) return false;
            if(event.getAction()==KeyEvent.ACTION_DOWN && event.getRepeatCount()==0) {
                if(left || right) {
                    int next=index+(left?-1:1);
                    if(next>=0 && next<urls.size()) { index=next; load(); }
                } else if(player!=null) {
                    if(player.isPlaying()) { player.pause(); status("确定继续"); }
                    else { player.start(); status("确定暂停"); }
                } else if(task==null) load();
            }
            return true;
        });
        tv.show(box,()->{ stop(); worker.shutdownNow(); });
        box.getWindow().setLayout(Tv.FILL,Tv.FILL);
        load();
    }

    private void status(String text) {
        hint.setText(host.getString(R.string.photo_hint,index+1,urls.size(),text));
    }

    private void clearTimeout() {
        if(timeout!=null) { hint.removeCallbacks(timeout); timeout=null; }
    }

    private void stop() {
        clearTimeout();
        if(task!=null) { task.cancel(); task=null; }
        if(player!=null) {
            VideoView old=player;
            player=null;
            old.stopPlayback();
            frame.removeView(old);
        }
        if(file!=null) { file.delete(); file=null; }
    }

    private void fail() { stop(); status("无法播放，确定重试"); }

    private void load() {
        stop();
        status("加载中");
        String url=urls.get(index);
        Transport net=task=new Transport();
        worker.execute(()->{
            File temp=null;
            try {
                temp=File.createTempFile("photo-", ".mp4",host.getCacheDir());
                fetch(net,url,temp);
                File ready=temp;
                host.runOnUiThread(()->{
                    if(task!=net || !box.isShowing()) { ready.delete(); return; }
                    file=ready;
                    play();
                });
            } catch(Exception error) {
                if(temp!=null) temp.delete();
                host.runOnUiThread(()->{ if(task==net && box.isShowing()) fail(); });
            }
        });
    }

    void fetch(Transport net,String url,File temp) throws IOException {
        Call call=net.start(Transport.request(url).build(),18);
        try(Response res=call.execute()) {
            if(res.code()!=200 || res.body()==null || res.body().contentLength()>LIMIT) throw new IOException();
            try(FileOutputStream out=new FileOutputStream(temp)) {
                copy(res.body().byteStream(),out,LIMIT);
            }
        } finally { net.finished(call); }
    }

    private void play() {
        VideoView view=player=new VideoView(host);
        view.setOnErrorListener((mp,what,extra)->{ if(player==view) fail(); return true; });
        view.setOnPreparedListener(mp->{
            if(player!=view) return;
            clearTimeout();
            mp.setLooping(true);
            mp.setVolume(0,0);
            status("确定暂停");
        });
        frame.addView(view,new FrameLayout.LayoutParams(Tv.FILL,Tv.FILL,Gravity.CENTER));
        timeout=()->{ if(player==view) fail(); };
        hint.postDelayed(timeout,12000);
        view.setVideoPath(file.getAbsolutePath());
        view.start();
    }
}
