package com.example.piliplus.tv.legacy;

import android.app.Activity;
import android.app.Dialog;
import android.graphics.Color;
import android.graphics.drawable.ColorDrawable;
import android.view.*;
import android.widget.*;

final class SettingsPanel extends Dialog {
    private final Tv tv;
    private final SettingsTabs state;
    private final String[] labels;
    private final Tv.Choice action;
    private final TextView[] tabs=new TextView[SettingsTabs.TITLES.length];
    private final TextView[] rows=new TextView[6];
    private final TextView hint;

    SettingsPanel(Activity host,Tv tv,SettingsTabs state,String[] labels,String details,Tv.Choice action) {
        super(host);
        this.tv=tv; this.state=state; this.labels=labels; this.action=action;
        requestWindowFeature(Window.FEATURE_NO_TITLE);
        getWindow().setBackgroundDrawable(new ColorDrawable(Color.TRANSPARENT));
        getWindow().setWindowAnimations(0);
        LinearLayout panel=tv.line(true);
        panel.setPadding(tv.px(26),tv.px(16),tv.px(26),tv.px(16));
        tv.paint(panel,tv.theme.panel,20);
        panel.addView(tv.label("设置",30,tv.theme.text,true),Tv.FILL,tv.px(46));
        LinearLayout bar=tv.line(false);
        panel.addView(bar,Tv.FILL,tv.px(54));
        for(int i=0;i<tabs.length;i++) {
            final int tab=i;
            TextView view=tabs[i]=tv.label(SettingsTabs.TITLES[i],22,tv.theme.text,true);
            view.setGravity(Gravity.CENTER);
            view.setFocusable(true);
            view.setOnClickListener(v->{ state.tab=tab; state.select(-1); paint(); });
            bar.addView(view,Tv.flex(false));
        }
        hint=tv.label("",18,tv.theme.muted,false);
        panel.addView(hint,Tv.FILL,tv.px(44));
        for(int i=0;i<rows.length;i++) {
            final int row=i;
            TextView view=rows[i]=tv.label("",23,tv.theme.text,false);
            view.setPadding(tv.px(18),0,tv.px(18),0);
            view.setFocusable(true);
            view.setOnClickListener(v->{ state.select(row); choose(); });
            panel.addView(view,Tv.FILL,tv.px(56));
        }
        panel.addView(tv.label(details,17,tv.theme.muted,false),Tv.FILL,tv.px(42));
        setContentView(panel);
    }

    private Runnable unbind;
    void open() {
        tv.show(this,()->{ if(unbind!=null) unbind.run(); });
        getWindow().setLayout(tv.px(1000),Tv.WRAP);
        if(android.os.Build.VERSION.SDK_INT>=33) Gesture.bind(this);
        paint();
    }

    @android.annotation.TargetApi(33)
    private static final class Gesture {
        static void bind(SettingsPanel dialog) {
            android.window.OnBackInvokedDispatcher dispatcher=dialog.getOnBackInvokedDispatcher();
            android.window.OnBackInvokedCallback callback=dialog::back;
            dispatcher.registerOnBackInvokedCallback(android.window.OnBackInvokedDispatcher.PRIORITY_OVERLAY,callback);
            dialog.unbind=()->dispatcher.unregisterOnBackInvokedCallback(callback);
        }
    }

    private void paint() {
        for(int i=0;i<tabs.length;i++) {
            boolean selected=i==state.tab;
            boolean focused=selected && state.row<0;
            tv.paint(tabs[i],focused?tv.theme.accent:selected?tv.theme.selector:tv.theme.panel,12);
            tabs[i].setTextColor(focused?tv.theme.onAccent:selected?tv.theme.accent:tv.theme.muted);
        }
        int[] options=SettingsTabs.ROWS[state.tab];
        for(int i=0;i<rows.length;i++) {
            rows[i].setVisibility(i<options.length?View.VISIBLE:View.INVISIBLE);
            if(i>=options.length) continue;
            rows[i].setText(labels[options[i]]);
            tv.paint(rows[i],state.row==i?tv.theme.selector:tv.theme.panel,10);
            rows[i].setTextColor(state.row==i?tv.theme.accent:tv.theme.text);
        }
        hint.setText(state.row<0?"左右切换分类    下键或确定进入选项    返回退出":"上下选择    确定修改    返回分类");
        (state.row<0?tabs[state.tab]:rows[state.row]).requestFocus();
    }

    private void choose() {
        if(state.row<0) { state.select(state.remembered[state.tab]); paint(); return; }
        int item=state.active();
        dismiss();
        action.pick(item);
    }

    private void back() {
        if(state.row>=0) { state.select(-1); paint(); }
        else cancel();
    }

    @Override public boolean dispatchKeyEvent(KeyEvent e) {
        int key=e.getKeyCode();
        if(Tv.back(key)) {
            if(e.getAction()==KeyEvent.ACTION_UP && !e.isCanceled()) back();
            return true;
        }
        if(!Tv.arrow(key) && !Tv.ok(key)) return super.dispatchKeyEvent(e);
        if(e.getAction()!=KeyEvent.ACTION_DOWN) return true;
        if(Tv.ok(key)) { if(e.getRepeatCount()==0) choose(); return true; }
        if(key==KeyEvent.KEYCODE_DPAD_LEFT || key==KeyEvent.KEYCODE_DPAD_RIGHT) {
            state.move(key==KeyEvent.KEYCODE_DPAD_LEFT?-1:1);
        } else if(key==KeyEvent.KEYCODE_DPAD_UP) state.select(state.row-1);
        else state.select(state.row<0?state.remembered[state.tab]:state.row+1);
        paint();
        return true;
    }
}
