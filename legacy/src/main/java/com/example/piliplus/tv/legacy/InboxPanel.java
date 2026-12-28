package com.example.piliplus.tv.legacy;

import android.app.*;
import android.view.WindowManager;
import java.util.*;
import java.util.concurrent.ExecutorService;

final class InboxPanel {
    private final Activity host;
    private final Tv tv;
    private final ExecutorService workers;
    private final Account.Login owner;
    private Catalog task;
    private Set<String> withdrawn=Collections.synchronizedSet(new HashSet<String>());
    private boolean closed;

    InboxPanel(Activity host,Tv tv,ExecutorService workers,Account.Login owner) {
        this.host=host; this.tv=tv; this.workers=workers; this.owner=owner;
    }

    void close() { closed=true; cancel(); }

    private void cancel() {
        if(task!=null) task.net.cancel();
        task=null;
    }

    private boolean valid() {
        if(closed || host.isFinishing()) return false;
        if(owner!=null && owner==Account.currentLogin()) return true;
        tv.note("登录状态已变化，请重新进入私信");
        close();
        return false;
    }

    private static void secure(Dialog dialog) {
        dialog.getWindow().addFlags(WindowManager.LayoutParams.FLAG_SECURE);
    }

    interface Work { Runnable run(Catalog c) throws Exception; }

    private void request(boolean write,Work work,Runnable back) {
        if(!valid()) return;
        Catalog c=task=new Catalog();
        Runnable stop=()->{ cancel(); if(write) tv.note("请重新核对设置状态"); back.run(); };
        Dialog busy=tv.menu("私信",write?"正在保存…":"正在读取…",new String[]{"返回"},0,i->stop.run(),stop);
        workers.execute(()->{
            Runnable action;
            try { action=work.run(c); }
            catch(Exception | OutOfMemoryError failure) {
                String reason=failure instanceof Transport.Failure?failure.getMessage():"私信暂时无法加载";
                action=()->tv.menu("私信",write?"保存结果未确认，请重新查看设置":reason,
                    new String[]{"返回"},0,i->back.run(),back);
            }
            Runnable done=action;
            host.runOnUiThread(()->{
                if(task!=c || closed) return;
                busy.dismiss();
                cancel();
                if(valid()) done.run();
            });
        });
    }

    void load(long peer,long before,Runnable back) {
        Set<String> keys=withdrawn;
        request(false,c->{
            Inbox page=Inbox.load(c,owner,peer,before,keys);
            return ()->show(page,0,back);
        },back);
    }

    private Runnable returnPage(long peer,long before,Runnable back) {
        return ()->load(peer,before,back);
    }

    private void show(Inbox page,int focus,Runnable back) {
        if(!valid()) return;
        boolean list=page.peer==0;
        List<String> labels=new ArrayList<>();
        for(Inbox.Item item:page.items) {
            String preview=item.body.replace((char)10,' ').replace((char)13,' ');
            labels.add(item.label+"    "+(preview.length()>90?preview.substring(0,90)+"…":preview));
        }
        int more=labels.size();
        if(page.next>0) labels.add(list?"更多会话":"更早消息");
        int refresh=labels.size();
        labels.add("刷新");
        if(!list) labels.add("聊天设置");
        secure(tv.menu(list?"私信":"私信 · UID "+page.peer,
                page.items.isEmpty()?"本页暂无可显示的私信":"确定查看    返回上页    不主动发送已读回执",
                labels.toArray(new String[0]),focus,i->{
                    if(!valid()) return;
                    Runnable here=()->show(page,i,back);
                    if(i==refresh) load(page.peer,page.before,back);
                    else if(i>refresh) settings(page.peer,here);
                    else if(i==more) load(page.peer,page.next,returnPage(page.peer,page.before,back));
                    else {
                        Inbox.Item item=page.items.get(i);
                        if(list) { withdrawn=Collections.synchronizedSet(new HashSet<String>()); load(item.uid,0,here); }
                        else if(item.photo!=null) {
                            here.run();
                            tv.privatePhoto(item.photo);
                        }
                        else secure(tv.reader(item.label,item.body,null,null,here));
                    }
                },back));
    }

    private void settings(long peer,Runnable back) {
        if(!valid()) return;
        secure(tv.menu("聊天设置","UID "+peer,new String[]{"消息免打扰","消息推送"},0,i->{
            boolean push=i==1;
            String name=push?"消息推送":"消息免打扰";
            Runnable again=()->settings(peer,back);
            request(false,c->{
                int old=Inbox.state(Inbox.call(c,owner,Inbox.setting(owner,peer,push,-1)),push,peer);
                return ()->secure(tv.menu(name,"UID "+peer+"    "+(old==1?"开 → 关":"关 → 开"),
                    new String[]{"取消","确认修改"},0,k->{
                        if(k==0) { again.run(); return; }
                        request(true,net->{
                            Inbox.call(net,owner,Inbox.setting(owner,peer,push,1-old));
                            return ()->{ tv.note("设置已提交"); again.run(); };
                        },again);
                    },again));
            },again);
        },back));
    }
}
