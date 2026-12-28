package com.example.piliplus.tv.legacy;

import android.app.Activity;
import android.app.Dialog;
import java.util.concurrent.Executor;

final class SubscriptionMenu {
    final Activity host;
    final Tv tv;
    final Executor worker;
    final Account.Login who;
    private Dialog panel;
    private Catalog task;

    SubscriptionMenu(Activity host,Tv tv,Executor worker,Account.Login who) {
        this.host=host;
        this.tv=tv;
        this.worker=worker;
        this.who=who;
    }

    void close() {
        if(task!=null) task.net.cancel();
        task=null;
        if(panel!=null) panel.dismiss();
        panel=null;
    }

    private boolean active(Catalog c) {
        if(task!=c || host.isFinishing()) return false;
        close();
        if(who!=Account.currentLogin()) { tv.note("登录状态已变化"); return false; }
        return true;
    }

    void check(Video video,Catalog.Detail cached,Runnable back) {
        Catalog c=task=new Catalog();
        Runnable stop=()->{close();back.run();};
        panel=tv.menu("订阅合集","正在核对合集和账号状态",new String[]{"返回"},0,i->stop.run(),stop);
        worker.execute(()->{
            try {
                CloudFavorites.check(who);
                Catalog.Detail info=cached==null?c.details(video):cached;
                if(info.albumId<=0 || info.video.aid<=0 || !video.bvid.equals(info.video.bvid))
                    throw new Transport.Failure("当前视频没有可订阅的合集");
                boolean subscribed=Subscriptions.state(VideoAction.call(c.net,who,info.video.aid,null));
                host.runOnUiThread(()->{
                    if(active(c)) confirm(info.albumId,info.albumTitle,subscribed,false,back,back);
                });
            } catch(Exception | OutOfMemoryError e) {
                host.runOnUiThread(()->{
                    if(active(c)) { tv.note(Transport.explain(e)); back.run(); }
                });
            }
        });
    }

    void confirm(long id,String title,boolean subscribed,boolean folder,Runnable back,Runnable refresh) {
        String action=subscribed?"取消订阅":"订阅合集";
        panel=tv.menu(action,title,new String[]{"返回","确认"+action},0,i->{
            if(i==0) { back.run(); return; }
            Catalog c=task=new Catalog();
            Runnable stop=()->{close();tv.note("结果未知，请刷新订阅列表核对");back.run();};
            panel=tv.menu(action,"正在提交，请勿重复操作",new String[]{"停止等待"},0,n->stop.run(),stop);
            worker.execute(()->{
                String message;
                try {
                    CloudFavorites.submit(c.net,who,Subscriptions.build(who,id,subscribed,folder),"订阅");
                    message=action+"成功";
                } catch(Exception e) {
                    message=e instanceof Transport.Failure?e.getMessage():"结果未知，请刷新订阅列表核对";
                }
                String result=message;
                host.runOnUiThread(()->{
                    if(active(c)) { tv.note(result); refresh.run(); }
                });
            });
        },back);
    }
}
