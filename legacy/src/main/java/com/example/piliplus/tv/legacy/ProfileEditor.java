package com.example.piliplus.tv.legacy;

import android.app.*;
import android.view.WindowManager;
import android.widget.EditText;
import java.util.concurrent.ExecutorService;

final class ProfileEditor {
    private final Activity host;
    private final Tv tv;
    private final ExecutorService workers;
    private final AvatarEditor avatar;
    private final Account.Login owner;
    private final Runnable exit;
    private Transport active;
    private boolean closed;
    private Profile profile;
    private int focus;

    ProfileEditor(Activity host,Tv tv,ExecutorService workers,AvatarEditor avatar,Account.Login owner,Runnable exit) {
        this.host=host; this.tv=tv; this.workers=workers; this.avatar=avatar; this.owner=owner; this.exit=exit;
    }

    void close() {
        closed=true;
        if(active!=null) active.cancel();
        active=null;
        profile=null;
    }

    private void leave() { close(); exit.run(); }

    private boolean valid() {
        if(closed || host.isFinishing()) return false;
        if(owner!=null && owner==Account.currentLogin()) return true;
        tv.note("登录账号已变化");
        leave();
        return false;
    }

    void open() {
        if(!valid()) return;
        if(owner.access.isEmpty() || !owner.writable()) fallback("修改昵称、签名、性别和生日需要 TV 扫码登录。");
        else run(-1,null);
    }

    private void fallback(String reason) {
        boolean retry=!owner.access.isEmpty() && owner.writable();
        tv.menu("编辑资料",reason,retry?new String[]{"修改头像","重新读取资料"}:new String[]{"修改头像"},0,i->{
            if(i==0) avatar.pick(this::leave);
            else open();
        },this::leave);
    }

    private void run(int index,String value) {
        if(!valid()) return;
        Transport task=active=new Transport();
        boolean write=index>=0;
        Runnable stop=()->{
            task.cancel();
            active=null;
            if(write) tv.note("提交结果未确认，请重新查看资料");
            leave();
        };
        Dialog busy=tv.menu("编辑资料",write?"正在提交…":"正在读取资料…",new String[]{"返回"},0,i->stop.run(),stop);
        workers.execute(()->{
            Runnable result;
            try {
                Profile loaded=Profile.execute(task,owner,index,value);
                result=()->{
                    if(write) {
                        tv.note("已提交，请以平台审核结果为准");
                        profile=null;
                        open();
                    } else { profile=loaded; show(); }
                };
            } catch(Exception | OutOfMemoryError error) {
                String message=error instanceof Transport.Failure?error.getMessage():
                        write?"提交结果未知，请重新读取资料后核对":"无法读取资料";
                result=()->fallback(message);
            }
            Runnable done=result;
            host.runOnUiThread(()->{
                if(active!=task || !valid()) return;
                active=null;
                busy.dismiss();
                done.run();
            });
        });
    }

    private void show() {
        if(!valid()) return;
        String[] rows=new String[5];
        for(int i=0;i<4;i++) rows[i]=Profile.LABEL[i]+"    "+Profile.display(i,profile.values[i]);
        rows[4]="修改头像";
        Dialog panel=tv.menu("编辑资料 · UID "+owner.uid,"确定编辑，返回退出",rows,focus,i->{
            focus=i;
            if(i==4) avatar.pick(this::show);
            else if(i==2) tv.menu("性别","",Profile.SEX,Integer.parseInt(profile.values[2]),
                    n->confirm(2,Integer.toString(n)),this::show);
            else edit(i);
        },this::leave);
        panel.getWindow().addFlags(WindowManager.LayoutParams.FLAG_SECURE);
    }

    private void edit(int i) {
        if(!valid()) return;
        EditText field=new EditText(host);
        field.setSingleLine();
        field.setSaveEnabled(false);
        field.setText(profile.values[i]);
        field.selectAll();
        AlertDialog dialog=new AlertDialog.Builder(host).setTitle(Profile.LABEL[i])
                .setMessage(i==3?"生日格式 2000-01-01":i==0?"昵称最多 16 字，修改可能消耗 6 枚硬币":"签名最多 70 字，留空可清除")
                .setView(field).setNegativeButton("取消",(d,k)->show()).setPositiveButton("下一步",null).create();
        dialog.setOnCancelListener(d->show());
        dialog.getWindow().addFlags(WindowManager.LayoutParams.FLAG_SECURE);
        tv.show(dialog);
        dialog.getButton(AlertDialog.BUTTON_POSITIVE).setOnClickListener(v->{
            try {
                String value=Profile.validate(i,field.getText().toString());
                dialog.dismiss();
                confirm(i,value);
            } catch(java.io.IOException error) { tv.note(error.getMessage()); field.requestFocus(); }
        });
        field.requestFocus();
    }

    private void confirm(int index,String value) {
        if(!valid()) return;
        if(profile.values[index].equals(value)) { show(); return; }
        AlertDialog dialog=new AlertDialog.Builder(host).setTitle("修改"+Profile.LABEL[index]+" · UID "+owner.uid)
                .setMessage((index==0?"修改昵称可能消耗 6 枚硬币。\n":"")+
                        (index==1 && value.isEmpty()?"清除签名":Profile.display(index,value)))
                .setNegativeButton("取消",(d,k)->show()).setPositiveButton("确认保存",(d,k)->run(index,value)).create();
        dialog.setOnCancelListener(d->show());
        dialog.getWindow().addFlags(WindowManager.LayoutParams.FLAG_SECURE);
        tv.show(dialog);
        dialog.getButton(AlertDialog.BUTTON_NEGATIVE).requestFocus();
    }
}
