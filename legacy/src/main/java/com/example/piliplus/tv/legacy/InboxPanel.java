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
    private long changedPeer;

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
        Runnable stop=()->{ cancel(); if(write) tv.note("操作结果未确认，请刷新核对"); back.run(); };
        Dialog busy=tv.menu("私信",write?"正在保存…":"正在读取…",new String[]{"返回"},0,i->stop.run(),stop);
        workers.execute(()->{
            Runnable action;
            try { action=work.run(c); }
            catch(Exception | OutOfMemoryError failure) {
                String reason=failure instanceof Transport.Failure?failure.getMessage():"私信暂时无法加载";
                action=()->tv.menu("私信",write?"操作结果未确认，请刷新核对":reason,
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
        if(!list) {
            labels.add("聊天设置");
            if(owner.writable() && page.peer!=owner.uid) labels.add("发送文字私信");
        }
        Tv.MenuDialog panel=tv.menu(list?"私信":"私信 · UID "+page.peer,
                page.items.isEmpty()?"本页暂无可显示的私信":"确定查看    长按管理    不主动发送已读回执",
                labels.toArray(new String[0]),focus,i->{
                    if(!valid()) return;
                    Runnable here=()->show(page,i,back);
                    if(i==refresh) load(page.peer,page.before,back);
                    else if(i==refresh+1) settings(page.peer,here);
                    else if(i==refresh+2) compose(page.peer,"",here,()->load(page.peer,0,back));
                    else if(i==more) load(page.peer,page.next,returnPage(page.peer,page.before,back));
                    else {
                        Inbox.Item item=page.items.get(i);
                        if(list) {
                            Set<String> keys=Collections.synchronizedSet(new HashSet<String>());
                            withdrawn=keys;
                            load(item.uid,0,()->{
                                if(changedPeer==item.uid) {
                                    changedPeer=0;
                                    load(0,page.before,back);
                                    return;
                                }
                                Inbox.redact(item,keys);
                                here.run();
                            });
                        }
                        else if(item.photo!=null) {
                            here.run();
                            tv.privatePhoto(item.photo);
                        }
                        else secure(tv.reader(item.label,item.body,null,null,here));
                    }
                },back);
        secure(panel);
        panel.list.setOnItemLongClickListener((parent,view,index,id)->{
            if(index<0 || index>=page.items.size() || !valid() || !panel.isShowing()) return false;
            Inbox.Item item=page.items.get(index);
            List<Inbox.Action> actions=page.actions(item);
            if(actions.isEmpty()) { tv.note("当前消息没有可用操作"); return true; }
            panel.dismiss();
            Runnable here=()->show(page,index,back);
            String[] options=new String[actions.size()];
            for(int k=0;k<options.length;k++) options[k]=actions.get(k).label;
            long peer=list?item.uid:page.peer;
            secure(tv.menu("管理私信","UID "+peer,options,0,k->{
                Inbox.Action action=actions.get(k);
                String subtitle="UID "+peer;
                if(action==Inbox.Action.REMOVE) subtitle+="    删除该会话后无法撤销";
                if(action==Inbox.Action.RECALL) subtitle+="    "+item.label+"    "+item.body;
                secure(tv.menu(action.label,subtitle,new String[]{"取消","确认"+action.label},0,confirm->{
                    if(confirm==0) { here.run(); return; }
                    request(true,c->{
                        Inbox.call(c,owner,page.mutation(c,item,action));
                        return ()->{
                            if(action==Inbox.Action.RECALL) withdrawn.add(item.recallKey);
                            tv.note(action.label+"已提交");
                            load(page.peer,page.before,back);
                        };
                    },here);
                },here));
            },here));
            return true;
        });
    }

    void compose(long peer,String draft,Runnable back,Runnable sent) {
        if(!valid()) return;
        if(!owner.writable() || peer<=0 || peer==owner.uid) {
            tv.note("无法向该账号发送私信"); back.run(); return;
        }
        android.widget.EditText input=new android.widget.EditText(host);
        input.setHint("输入私信，最多 500 字");
        input.setMaxLines(4);
        input.setText(draft);
        input.setSelection(draft.length());
        input.setSaveEnabled(false);
        input.setInputType(android.text.InputType.TYPE_CLASS_TEXT | android.text.InputType.TYPE_TEXT_FLAG_MULTI_LINE |
                android.text.InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS);
        AlertDialog editor=new AlertDialog.Builder(host).setTitle("发送给 UID "+peer).setMessage("返回收起键盘，在末行按下键进入下一步").setView(input)
                .setNegativeButton("取消",(d,i)->back.run()).setPositiveButton("下一步",null).create();
        editor.setOnCancelListener(d->back.run());
        secure(editor);
        tv.show(editor);
        editor.getButton(AlertDialog.BUTTON_POSITIVE).setOnClickListener(v->{
            String value;
            try { value=Inbox.validateText(input.getText().toString()); }
            catch(java.io.IOException invalid) { tv.note(invalid.getMessage()); input.requestFocus(); return; }
            editor.dismiss();
            if(!valid()) return;
            Runnable edit=()->compose(peer,value,back,sent);
            AlertDialog confirm=new AlertDialog.Builder(host).setTitle("向 UID "+peer+" 发送私信？")
                    .setMessage(value).setNegativeButton("继续编辑",(d,i)->edit.run())
                    .setPositiveButton("确认发送",(d,i)->request(true,c->{
                        Inbox.call(c,owner,Inbox.send(c,owner,peer,value));
                        return ()->{ changedPeer=peer; tv.note("已发送"); sent.run(); };
                    },edit)).create();
            confirm.setOnCancelListener(d->edit.run());
            secure(confirm);
            tv.show(confirm);
            confirm.getButton(AlertDialog.BUTTON_NEGATIVE).requestFocus();
        });
        android.widget.Button next=editor.getButton(AlertDialog.BUTTON_POSITIVE);
        input.setOnKeyListener((v,key,e)->{
            if(key!=android.view.KeyEvent.KEYCODE_DPAD_DOWN ||
                    e.getAction()!=android.view.KeyEvent.ACTION_DOWN || input.getLayout()==null) return false;
            int cursor=input.getSelectionEnd();
            if(cursor<0 || input.getLayout().getLineForOffset(cursor)<input.getLayout().getLineCount()-1) return false;
            return next.requestFocusFromTouch();
        });
        input.requestFocus();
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
