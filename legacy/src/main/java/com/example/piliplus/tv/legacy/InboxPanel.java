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

    void open(int focus,Runnable back) {
        if(!valid()) return;
        tv.menu("私信","UID "+owner.uid,new String[]{"私信列表","折叠消息","消息设置","消息屏蔽词"},focus,i->{
            Runnable here=()->open(i,back);
            if(i==0) load(0,0,here);
            else if(owner.access.isEmpty() || !owner.writable()) {
                tv.note("此功能需要 TV 扫码登录"); here.run();
            } else if(i==1) groups(0,here);
            else if(i==3) words(here);
            else options(0,new HashSet<Long>(),0,here);
        },back);
    }

    private void words(Runnable back) {
        request(false,c->{
            ImOptions.Words page=new ImOptions.Words(ImWire.call(c,owner,ImWire.Method.KeywordBlockingList,new ImWire()));
            return ()->wordRows(page,0,back);
        },back);
    }

    private void wordRows(ImOptions.Words page,int focus,Runnable back) {
        if(!valid()) return;
        List<String> rows=new ArrayList<>();
        rows.add("添加屏蔽词");
        for(String word:page.entries) rows.add("移除    "+word);
        String hint="共 "+page.entries.size()+" 条"+(page.limit>0?"，上限 "+page.limit+" 条":"");
        secure(tv.menu("消息屏蔽词",hint,rows.toArray(new String[0]),focus,i->{
            Runnable here=()->wordRows(page,i,back);
            if(i>0) { wordChange(page.entries.get(i-1),false,here,back); return; }
            android.widget.EditText field=new android.widget.EditText(host);
            field.setSingleLine();
            field.setSaveEnabled(false);
            field.setHint(page.chars>0?"每条最多 "+page.chars+" 字":"请输入屏蔽词");
            AlertDialog editor=new AlertDialog.Builder(host).setTitle("添加消息屏蔽词").setView(field)
                    .setNegativeButton("取消",(d,k)->here.run()).setPositiveButton("下一步",null).create();
            editor.setOnCancelListener(d->here.run());
            secure(editor);
            tv.show(editor);
            editor.getButton(AlertDialog.BUTTON_POSITIVE).setOnClickListener(v->{
                try {
                    String word=page.validate(field.getText().toString());
                    editor.dismiss();
                    wordChange(word,true,here,back);
                } catch(java.io.IOException error) { tv.note(error.getMessage()); field.requestFocus(); }
            });
            field.requestFocus();
        },back));
    }

    private void wordChange(String word,boolean add,Runnable here,Runnable back) {
        if(!valid()) return;
        Runnable reload=()->words(back);
        secure(tv.menu(add?"添加消息屏蔽词":"移除消息屏蔽词",word,new String[]{"取消","确认"},0,i->{
            if(i==0) { here.run(); return; }
            request(true,c->{
                ImWire.call(c,owner,add?ImWire.Method.KeywordBlockingAdd:ImWire.Method.KeywordBlockingDelete,
                        new ImWire().text(1,word));
                return ()->{ tv.note("已提交"); reload.run(); };
            },reload);
        },here));
    }

    private void groups(int focus,Runnable back) {
        if(!valid()) return;
        tv.menu("折叠消息","选择分组",ImOptions.GROUPS,focus,
                i->fold(i,new ImWire(),Inbox.Focus.FIRST,()->groups(i,back)),back);
    }

    private void fold(int group,ImWire cursor,Inbox.Focus focus,Runnable back) {
        request(false,c->{
            ImWire reply=ImWire.call(c,owner,ImWire.Method.SessionSecondary,ImOptions.Fold.query(group,cursor));
            ImOptions.Fold page=new ImOptions.Fold(reply,cursor);
            return ()->foldRows(group,cursor,page,focus.position(page.items,page.next!=null),back);
        },back);
    }

    private void foldRows(int group,ImWire cursor,ImOptions.Fold page,int focus,Runnable back) {
        if(!valid()) return;
        List<String> rows=new ArrayList<>();
        for(Inbox.Item item:page.items) rows.add(item.label+"    "+Video.clean(item.body));
        int more=rows.size();
        if(page.next!=null) rows.add("更多会话");
        int refresh=rows.size();
        rows.add("刷新");
        secure(tv.menu(ImOptions.GROUPS[group],page.items.isEmpty()?"暂无私信":"确定查看聊天记录",
                rows.toArray(new String[0]),focus,i->{
            if(i==refresh) fold(group,cursor,Inbox.Focus.REFRESH,back);
            else if(i==more) fold(group,page.next,Inbox.Focus.FIRST,foldBack(group,cursor,back));
            else {
                Inbox.Item item=page.items.get(i);
                Set<String> keys=Collections.synchronizedSet(new HashSet<String>());
                withdrawn=keys;
                load(item.uid,0,()->{
                    if(changedPeer==item.uid) { changedPeer=0; fold(group,cursor,Inbox.Focus.row(item,i),back); return; }
                    Inbox.redact(item,keys);
                    foldRows(group,cursor,page,i,back);
                });
            }
        },back));
    }

    private Runnable foldBack(int group,ImWire cursor,Runnable back) {
        return ()->fold(group,cursor,Inbox.Focus.MORE,back);
    }

    private void options(long type,Set<Long> ancestors,int focus,Runnable back) {
        if(ancestors.contains(type) || ancestors.size()>=8) { tv.note("消息设置页面重复"); back.run(); return; }
        request(false,c->{
            ImOptions page=new ImOptions(ImWire.call(c,owner,ImWire.Method.GetImSettings,new ImWire().set(1,type)));
            return ()->optionRows(page,type,ancestors,focus,back);
        },back);
    }

    private void optionRows(ImOptions page,long type,Set<Long> ancestors,int focus,Runnable back) {
        if(!valid()) return;
        if(page.options.isEmpty()) { tv.note("暂无可调整的消息设置"); back.run(); return; }
        List<String> rows=new ArrayList<>();
        for(ImOptions.Option o:page.options) rows.add(o.title+"    "+o.previous);
        secure(tv.menu(page.title,"确定查看或修改",rows.toArray(new String[0]),Math.min(focus,rows.size()-1),i->{
            ImOptions.Option option=page.options.get(i);
            Runnable here=()->optionRows(page,type,ancestors,i,back);
            Runnable reload=()->options(type,ancestors,i,back);
            if(option.child>0) {
                Set<Long> seen=new HashSet<>(ancestors);
                seen.add(type);
                options(option.child,seen,0,reload);
                return;
            }
            Tv.Choice pick=index->{
                if(index==option.selected) { here.run(); return; }
                String label=option.toggle?(index==1?"开":"关"):option.choices.get(index);
                secure(tv.menu("修改消息设置",option.title+"    "+option.previous+" → "+label,
                    new String[]{"取消","确认保存"},0,k->{
                        if(k==0) { here.run(); return; }
                        request(true,c->{
                            ImWire.call(c,owner,ImWire.Method.SetImSettings,option.change(index));
                            return ()->{ tv.note("设置已提交"); reload.run(); };
                        },reload);
                    },here));
            };
            if(option.toggle) pick.pick(1-option.selected);
            else secure(tv.menu(option.title,"选择通知方式",option.choices.toArray(new String[0]),
                    Math.max(0,option.selected),pick,here));
        },back));
    }

    void load(long peer,long before,Runnable back) {
        load(peer,before,Inbox.Focus.FIRST,back);
    }

    private void load(long peer,long before,Inbox.Focus focus,Runnable back) {
        Set<String> keys=withdrawn;
        request(false,c->{
            Inbox page=Inbox.load(c,owner,peer,before,keys);
            return ()->show(page,focus.position(page.items,page.next>0),back);
        },back);
    }

    // A successful send takes us to the newest messages. Back from there
    // must exit the thread instead of replaying its previous pagination stack.
    private final class Previous implements Runnable {
        final long peer,before;
        final Runnable back,exit;
        Previous(long peer,long before,Runnable back) {
            this.peer=peer;
            this.before=before;
            this.back=back;
            exit=back instanceof Previous?((Previous)back).exit:back;
        }
        public void run() { load(peer,before,Inbox.Focus.MORE,back); }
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
                    if(i==refresh) load(page.peer,page.before,Inbox.Focus.REFRESH,back);
                    else if(i==refresh+1) settings(page.peer,here);
                    else if(i==refresh+2) compose(page.peer,"",here,()->load(page.peer,0,back instanceof Previous?((Previous)back).exit:back));
                    else if(i==more) load(page.peer,page.next,new Previous(page.peer,page.before,back));
                    else {
                        Inbox.Item item=page.items.get(i);
                        if(list) {
                            Set<String> keys=Collections.synchronizedSet(new HashSet<String>());
                            withdrawn=keys;
                            load(item.uid,0,()->{
                                if(changedPeer==item.uid) {
                                    changedPeer=0;
                                    load(0,page.before,Inbox.Focus.row(item,i),back);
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
                            load(page.peer,page.before,Inbox.Focus.row(item,index),back);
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
