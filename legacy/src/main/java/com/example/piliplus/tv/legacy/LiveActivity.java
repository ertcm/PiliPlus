package com.example.piliplus.tv.legacy;

import android.app.Activity;
import android.os.Bundle;
import android.view.*;
import android.widget.*;
import java.util.*;
import java.util.concurrent.*;

public final class LiveActivity extends Activity {
    private final ExecutorService worker=Executors.newSingleThreadExecutor();
    private Catalog request;
    private FrameLayout root;
    private TextView status;
    private VideoView player;
    private Tv tv;
    private Preferences prefs;
    private Comments overlay;
    private LiveChat chat;

    private void resetChat() {
        if(chat!=null) chat.close();
        chat=null;
        if(player!=null && player.isPlaying() && prefs.danmaku())
            chat=new LiveChat(room,overlay,prefs,worker);
    }
    private long room,anchor;
    private LiveMedal medal;
    private boolean medalChecked;

    private void checkMedal() {
        if(medalChecked || anchor<=0 || isFinishing() || request==null) return;
        android.content.SharedPreferences db=getSharedPreferences("live",0);
        Account.Login who=Account.currentLogin();
        if(!LiveMedal.enabled(who,db.getLong(LiveMedal.OWNER,0)) || who.uid==anchor) return;
        medalChecked=true;
        LiveMedal task=medal=new LiveMedal(db,who,anchor);
        new Thread(task::run,"legacy-live-medal").start();
    }
    private int route;
    private Live.Routes info;
    private int requestedQn;
    private boolean reduced;
    private List<String> routes=Collections.emptyList();
    private final LiveRouting routing=new LiveRouting();
    private boolean buffering,started;
    private String dimensions="";
    private String lastError="";
    private final Runnable timeout=()->fallback(buffering?"缓冲超时":"连接超时");
    private int waitIndex() {
        return LiveRouting.index(getSharedPreferences("live",0).getInt("waitIndex",1));
    }
    private void armTimeout() {
        root.removeCallbacks(timeout);
        root.postDelayed(timeout,LiveRouting.SECONDS[waitIndex()]*1000L);
    }
    private void begin(int index) {
        if(!reduced) lastError="";
        routing.begin(routes.size(),index);
        play(index);
    }
    private final Runnable checkFrame=new Runnable() {
        @Override public void run() {
            if(player==null || buffering) return;
            if(player.isPlaying() && player.getCurrentPosition()>0 && player.getWidth()>0) rendered();
            else root.postDelayed(this,500);
        }
    };
    private void rendered() {
        started=true;
        checkMedal();
        buffering=false;
        root.removeCallbacks(timeout);
        root.removeCallbacks(checkFrame);
        status.setText("");
        if(chat==null && prefs.danmaku()) chat=new LiveChat(room,overlay,prefs,worker);
    }

    @Override protected void onCreate(Bundle state) {
        super.onCreate(state);
        room=getIntent().getLongExtra("room",0);
        if(room<=0) { finish(); return; }
        prefs=new Preferences(this,true);
        tv=new Tv(this,prefs,true);
        tv.bindBack(this::finish);
        root=new FrameLayout(this);
        root.setBackgroundColor(0xff000000);
        status=tv.label("",24,0xffffffff,true);
        status.setGravity(Gravity.CENTER);
        status.setMaxLines(4);
        overlay=new Comments(this,tv,prefs);
        root.addView(overlay,-1,-1);
        root.addView(status,-1,-1);
        setContentView(root);
    }
    @Override protected void onStart() {
        super.onStart();
        if(room>0) load();
    }
    private int quality() {
        int q=getSharedPreferences("live",0).getInt("quality",0);
        return q>=0 && q<Live.QUALITY.length ? q : 0;
    }
    private void stopVideo() {
        dimensions="";
        started=false;
        buffering=false;
        if(chat!=null) chat.close();
        chat=null;
        root.removeCallbacks(timeout);
        root.removeCallbacks(checkFrame);
        if(player!=null) {
            VideoView old=player;
            player=null;
            old.stopPlayback();
            root.removeView(old);
        }
    }
    private void load() { load(Live.QUALITY[quality()],0); }

    private void load(int qn,int ceiling) {
        stopVideo();
        if(request!=null) request.net.cancel();
        Catalog c=request=new Catalog();
        requestedQn=qn;
        reduced=ceiling>0;
        info=null;
        if(!reduced) lastError="";
        status.setText(reduced?"线路已用尽，正在尝试"+Live.qualityName(qn)+"…":"正在获取直播线路…");
        routes=Collections.emptyList();
        worker.execute(()->{
            try {
                Live.Routes result=Live.routes(c,room,qn);
                if(ceiling>0) {
                    result.below(ceiling);
                    if(result.urls.isEmpty()) throw new Transport.Failure("直播间未返回更低画质");
                }
                runOnUiThread(()->{
                    if(request!=c || isFinishing()) return;
                    if(anchor!=result.anchor && medal!=null) {
                        medal.close();
                        medal=null;
                    }
                    anchor=result.anchor;
                    info=result;
                    routes=result.urls;
                    begin(LiveRouting.first(routes,getSharedPreferences("live",0).getString("preferred","")));
                });
            } catch(Exception | OutOfMemoryError e) {
                runOnUiThread(()->{
                    if(request==c) status.setText(getString(R.string.live_load_failure,Transport.explain(e)));
                });
            }
        });
    }
    private void fallback(String reason) {
        lastError=reason;
        stopVideo();
        int next=routing.next();
        if(next>=0) { play(next); return; }
        int lower=info==null || reduced || isFinishing() || request==null?0:info.lower(requestedQn);
        if(lower>0) load(lower,info.lowest());
        else status.setText(getString(R.string.live_routes_failure,reason));
    }
    private void play(int index) {
        stopVideo();
        route=index;
        status.setText(getString(R.string.live_connecting,index+1,routes.size()));
        VideoView view=player=new VideoView(this);
        root.addView(view,0,new FrameLayout.LayoutParams(-1,-1,Gravity.CENTER));
        view.setOnCompletionListener(mp->{ if(player==view) fallback("直播流已结束"); });
        view.setOnErrorListener((mp,what,extra)->{
            root.post(()->{ if(player==view) fallback("系统播放器错误 "+what+" / "+extra); });
            return true;
        });
        view.setOnPreparedListener(mp->{
            if(player!=view) return;
            videoSize(mp);
            mp.setOnInfoListener((source,what,extra)->{
                if(player!=view) return false;
                if(what==android.media.MediaPlayer.MEDIA_INFO_VIDEO_RENDERING_START) {
                    videoSize(source);
                    rendered();
                }
                else if(what==android.media.MediaPlayer.MEDIA_INFO_BUFFERING_START && !buffering) {
                    buffering=true;
                    status.setText("正在缓冲直播…");
                    armTimeout();
                } else if(what==android.media.MediaPlayer.MEDIA_INFO_BUFFERING_END && buffering) {
                    buffering=false;
                    root.removeCallbacks(checkFrame);
                    if(started) rendered(); else root.post(checkFrame);
                }
                return false;
            });
            status.setText("正在缓冲直播…");
            root.postDelayed(checkFrame,1000);
            mp.setScreenOnWhilePlaying(true);
            view.start();
        });
        armTimeout();
        view.setVideoPath(routes.get(index));
        view.start();
    }
    private void videoSize(android.media.MediaPlayer mp) {
        int width=mp.getVideoWidth(),height=mp.getVideoHeight();
        if(width>0 && height>0) dimensions="    "+width+" × "+height;
    }

    private void menu() {
        String[] items=new String[6+routes.size()];
        android.content.SharedPreferences db=getSharedPreferences("live",0);
        LiveLibrary library=LiveLibrary.load(db);
        items[2]=library.contains(room) ? "取消本机收藏" : "收藏直播间到本机";
        items[3]="直播弹幕    "+(!prefs.danmaku() ? "关闭" : chat==null ? "等待播放" : chat.state);
        items[0]="默认画质    "+Live.LABELS[quality()]+(info==null?"":"    实际 "+Live.qualityName(info.actual.get(route))+
                (reduced?" · 已临时降档":""));
        items[1]="重新连接";
        String preferred=db.getString("preferred","");
        items[4]="缓冲超时    "+LiveRouting.LABELS[waitIndex()];
        items[5]="首选直播 CDN    "+(preferred.isEmpty()?"自动":preferred);
        for(int i=0;i<routes.size();i++)
            items[i+6]=(i==route ? "当前 · " : "")+"线路 "+(i+1)+"    "+Live.qualityName(info.actual.get(i))+
                    "    "+android.net.Uri.parse(routes.get(i)).getHost();
        List<String> snapshot=routes;
        tv.menu("直播间 "+room+dimensions,getIntent().getStringExtra("title")+
                (lastError.isEmpty()?"":"\n上次线路 · "+lastError)+
                (medal!=null && medal.active()?"\n粉丝牌 · "+medal.status:""),items,0,i->{
            if(i==0) tv.menu("直播默认画质",(info==null?"":info.choices(route)+"\n")+
                    "可设其他房间的默认值。线路全部失败后最多临时降档一次。",Live.LABELS,quality(),q->{
                getSharedPreferences("live",0).edit().putInt("quality",q).apply();
                load();
            },this::menu);
            else if(i==2) {
                boolean added=library.toggle(new Live(room,getIntent().getStringExtra("title")));
                library.save(db);
                tv.note(added ? "已收藏到本机" : "已取消本机收藏");
            } else if(i==3) {
                tv.commentsMenu(prefs,()->overlay.configure(prefs.commentStyle()),this::resetChat,this::resetChat,this::menu);
            } else if(i==4) {
                tv.menu("缓冲超时","连接或持续缓冲超时后切换线路",LiveRouting.LABELS,waitIndex(),k->{
                    db.edit().putInt("waitIndex",k).apply();
                    if(player!=null && (buffering || !started)) armTimeout();
                    menu();
                },this::menu);
            } else if(i==5) {
                List<String> hosts=new ArrayList<>();
                hosts.add("自动");
                for(String url:snapshot) {
                    String host=LiveRouting.host(url);
                    if(!hosts.contains(host)) hosts.add(host);
                }
                tv.menu("首选直播 CDN","只在直播间提供该节点时优先使用，失败后自动切换",
                        hosts.toArray(new String[0]),Math.max(0,hosts.indexOf(preferred)),k->{
                    String choice=k==0?"":hosts.get(k);
                    db.edit().putString("preferred",choice).apply();
                    if(snapshot!=routes || routes.isEmpty()) load();
                    else {
                        int target=LiveRouting.first(routes,choice);
                        if(player==null || target!=route) begin(target);
                    }
                },this::menu);
            } else if(i==1 || snapshot!=routes) load();
            else begin(i-6);
        });
    }
    @Override public boolean dispatchKeyEvent(KeyEvent event) {
        int key=event.getKeyCode();
        if(key==KeyEvent.KEYCODE_PROG_GREEN) {
            if(event.getAction()==KeyEvent.ACTION_DOWN && event.getRepeatCount()==0) {
                prefs.set("danmaku",prefs.danmaku()?0:1);
                resetChat();
                tv.note(prefs.danmaku() ? "直播弹幕已开启" : "直播弹幕已关闭");
            }
            return true;
        }
        if(key==KeyEvent.KEYCODE_MENU || Tv.ok(key)) {
            if(!tv.showingDialog() && event.getAction()==KeyEvent.ACTION_DOWN && event.getRepeatCount()==0) {
                if(player==null && Tv.ok(key)) load(); else menu();
            }
            return true;
        }
        return super.dispatchKeyEvent(event);
    }
    @Override protected void onStop() {
        if(medal!=null) medal.close();
        medal=null;
        if(request!=null) request.net.cancel();
        request=null;
        if(root!=null) stopVideo();
        super.onStop();
    }
    @Override protected void onDestroy() {
        worker.shutdownNow();
        if(tv!=null) tv.close();
        super.onDestroy();
    }
}
