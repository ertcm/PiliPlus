package com.example.piliplus.tv.legacy;

import android.app.Activity;
import android.app.Dialog;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.Paint;
import android.graphics.drawable.ColorDrawable;
import android.graphics.drawable.GradientDrawable;
import android.view.*;
import android.widget.*;

final class SettingsPanel extends Dialog {
    private static final String[] SUMMARY = {
            "调整运行模式、外观、首页栏目和遥控器操作。",
            "调整默认画质、解码器、播放界面和连续播放方式。",
            "调整弹幕显示、空降助手、直播偏好和分区。",
            "管理登录账号、关注、粉丝和本机隐私。",
            "配置网络连接，查看缓存占用和诊断日志。",
            "检查兼容版更新，查看版本信息和开源许可。"
    };
    private final Tv tv;
    private final SettingsTabs state;
    private final String[] labels;
    private final Tv.Choice action;
    private final TextView[] tabs=new TextView[SettingsTabs.TITLES.length];
    private final View[] marks=new View[tabs.length];
    private final Row[] rows=new Row[6];
    private final TextView count, title, summary, selected, hint;
    private int lastTab=-1, lastRow=-1;

    SettingsPanel(Activity host,Tv tv,SettingsTabs state,String[] labels,String details,
                  Tv.Choice action,Runnable close) {
        super(host);
        this.tv=tv; this.state=state; this.labels=labels; this.action=action;
        requestWindowFeature(Window.FEATURE_NO_TITLE);
        Window window=getWindow();
        window.setBackgroundDrawable(new ColorDrawable(Color.TRANSPARENT));
        window.setWindowAnimations(0);
        window.clearFlags(WindowManager.LayoutParams.FLAG_DIM_BEHIND);
        window.setGravity(Gravity.RIGHT|Gravity.TOP);
        tv.onBack(this,close);

        LinearLayout panel=tv.line(true);
        panel.setBackgroundColor(tv.theme.bg);
        LinearLayout bar=tv.line(false);
        panel.addView(HomeChrome.header(tv,bar),Tv.FILL,tv.px(84));
        for(int i=0;i<tabs.length;i++) {
            final int tab=i;
            LinearLayout group=tv.line(true);
            group.setGravity(Gravity.CENTER);
            TextView view=tabs[i]=tv.label(section(i),21,tv.theme.text,true);
            view.setGravity(Gravity.CENTER);
            view.setPadding(tv.px(13),0,tv.px(13),0);
            view.setFocusable(true);
            view.setOnClickListener(v->{ state.tab=tab; state.select(-1); paint(); });
            group.addView(view,Tv.WRAP,tv.px(46));
            View mark=marks[i]=new View(host);
            tv.paint(mark,tv.theme.accent,2);
            group.addView(mark,tv.px(24),tv.px(4));
            bar.addView(group,Tv.WRAP,Tv.FILL);
        }

        LinearLayout body=tv.line(false);
        body.setGravity(Gravity.TOP);
        body.setPadding(tv.px(30),tv.px(4),tv.px(38),tv.px(20));
        panel.addView(body,Tv.flex(true));
        LinearLayout options=tv.line(true);
        options.setGravity(Gravity.TOP);
        body.addView(options,new LinearLayout.LayoutParams(0,Tv.FILL,3f));
        for(int i=0;i<rows.length;i++) {
            final int row=i;
            Row entry=rows[i]=new Row(host,tv);
            entry.setOnClickListener(v->{ state.select(row); paint(); choose(); });
            LinearLayout.LayoutParams lp=new LinearLayout.LayoutParams(Tv.FILL,tv.px(68));
            lp.bottomMargin=tv.px(8);
            options.addView(entry,lp);
        }

        LinearLayout card=tv.line(true);
        LinearLayout.LayoutParams lp=new LinearLayout.LayoutParams(0,Tv.WRAP,2f);
        lp.leftMargin=tv.px(40);
        body.addView(card,lp);
        decorate(card);
        LinearLayout heading=tv.line(false);
        heading.addView(new Sliders(host,tv),tv.px(40),tv.px(40));
        count=tv.label("",18,tv.theme.muted,false);
        count.setGravity(Gravity.RIGHT|Gravity.CENTER_VERTICAL);
        heading.addView(count,Tv.flex(false));
        card.addView(heading,Tv.FILL,tv.px(42));
        title=addText(card,28,tv.theme.text,true,21,1);
        summary=addText(card,18,tv.theme.muted,false,12,3);
        selected=addText(card,20,tv.theme.accent,true,24,2);
        hint=addText(card,17,tv.theme.muted,false,10,3);
        addText(card,15,tv.theme.muted,false,22,3).setText(details);
        setContentView(panel);
    }

    private static String section(int index) {
        String title=SettingsTabs.TITLES[index];
        return index==0 || index==1 || index==3 ? title+"设置" : title;
    }

    @SuppressWarnings("deprecation")
    private void decorate(LinearLayout card) {
        int start=Appearance.mix(tv.theme.bg,tv.theme.accent,16);
        GradientDrawable tint=new GradientDrawable(GradientDrawable.Orientation.TL_BR,
                new int[]{start,tv.theme.panel});
        tint.setCornerRadius(tv.px(26));
        tint.setStroke(tv.px(1),Appearance.mix(tv.theme.panel,tv.theme.text,13));
        card.setBackgroundDrawable(tint);
        int pad=tv.px(27);
        card.setPadding(pad,pad,pad,pad);
    }

    private TextView addText(LinearLayout parent,int size,int color,boolean bold,int gap,int lines) {
        TextView view=tv.label("",size,color,bold);
        view.setMaxLines(lines);
        view.setLineSpacing(0,1.22f);
        view.setPadding(0,tv.px(gap),0,0);
        parent.addView(view,Tv.FILL,Tv.WRAP);
        return view;
    }

    // Draw the small controls instead of relying on symbols missing from old TV fonts.
    private static final class Sliders extends View {
        final Paint ink=new Paint(Paint.ANTI_ALIAS_FLAG);
        Sliders(Activity host,Tv tv) {
            super(host);
            ink.setColor(tv.theme.accent);
            ink.setStrokeWidth(tv.px(3));
            ink.setStrokeCap(Paint.Cap.ROUND);
        }
        @Override protected void onDraw(Canvas canvas) {
            float u=getWidth()/40f;
            for(int i=0;i<3;i++) {
                float y=u*(8+12*i);
                canvas.drawLine(u*4,y,u*36,y,ink);
                canvas.drawCircle(u*(i==1?26:14),y,u*4,ink);
            }
        }
    }

    private static final class Row extends LinearLayout {
        final TextView name, value;
        final Tv tv;
        final Paint ink=new Paint(Paint.ANTI_ALIAS_FLAG);
        Row(Activity host,Tv tv) {
            super(host);
            this.tv=tv;
            setPadding(tv.px(23),0,tv.px(52),0);
            setFocusable(true);
            name=tv.label("",20,tv.theme.text,false);
            value=tv.label("",19,tv.theme.accent,false);
            value.setMaxWidth(tv.px(340));
            addView(name,Tv.flex(false));
            addView(value,Tv.WRAP,Tv.FILL);
            ink.setStrokeCap(Paint.Cap.ROUND);
            ink.setStrokeWidth(tv.px(2.5f));
        }

        void bind(String label) {
            int split=label.indexOf("    ");
            name.setText(split<0?label:label.substring(0,split));
            value.setText(split<0?"":label.substring(split+4));
        }

        void highlight(boolean focused) {
            Appearance theme=tv.theme;
            tv.paint(this,focused?theme.accent:theme.panel,17);
            name.setTextColor(focused?theme.onAccent:theme.text);
            value.setTextColor(focused?theme.onAccent:theme.accent);
            ink.setColor(focused?theme.onAccent:theme.muted);
        }

        @Override protected void dispatchDraw(Canvas canvas) {
            super.dispatchDraw(canvas);
            float x=getWidth()-tv.px(27), y=getHeight()/2f, size=tv.px(6);
            canvas.drawLine(x-size,y-size,x,y,ink);
            canvas.drawLine(x-size,y+size,x,y,ink);
        }
    }

    private Runnable unbind;
    void open() {
        tv.show(this,()->{ if(unbind!=null) unbind.run(); });
        if(!isShowing()) return;
        getWindow().setLayout(getContext().getResources().getDisplayMetrics().widthPixels-tv.px(80),Tv.FILL);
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
        boolean onTab=state.row<0;
        int[] options=SettingsTabs.ROWS[state.tab];
        if(lastTab!=state.tab || (lastRow<0)!=onTab) {
            for(int i=0;i<tabs.length;i++) {
                boolean active=i==state.tab, focused=active && onTab;
                if(focused) tv.paint(tabs[i],tv.theme.accent,23);
                else tabs[i].setBackgroundColor(Color.TRANSPARENT);
                tabs[i].setTextColor(focused?tv.theme.onAccent:active?tv.theme.text:tv.theme.muted);
                marks[i].setVisibility(active && !focused?View.VISIBLE:View.INVISIBLE);
            }
        }
        if(lastTab!=state.tab) {
            title.setText(section(state.tab));
            summary.setText(SUMMARY[state.tab]);
            for(int i=0;i<rows.length;i++) {
                rows[i].setVisibility(i<options.length?View.VISIBLE:View.GONE);
                if(i>=options.length) continue;
                rows[i].bind(labels[options[i]]);
                rows[i].highlight(state.row==i);
            }
        } else if(lastRow!=state.row) {
            if(lastRow>=0) rows[lastRow].highlight(false);
            if(!onTab) rows[state.row].highlight(true);
        }
        if(onTab) {
            count.setText("分类  "+(state.tab+1)+" / "+tabs.length);
            selected.setText("本栏共 "+options.length+" 项");
            hint.setText("左右选择分类，按下键或确认键进入");
        } else {
            count.setText("选项  "+(state.row+1)+" / "+options.length);
            selected.setText(labels[options[state.row]]);
            hint.setText(explain(state.active()));
        }
        lastTab=state.tab;
        lastRow=state.row;
        (onTab?tabs[state.tab]:rows[state.row]).requestFocus();
    }

    private static String explain(int item) {
        switch(item) {
            case 0: return "精简模式会降低封面分辨率、并发加载数量和弹幕密度。";
            case 1: return "实际可用画质取决于视频、账号权限和设备解码能力。";
            case 2: return "选择在首页按确认键后打开详情页或直接播放视频。";
            case 4: return "配置片段跳过方式、分类和空降助手服务器。";
            case 5: return SoftwarePlayer.HELP;
            case 8: return "按确认键切换连续播放。开启后会先播放分 P，再切换合集视频。";
            case 11: return "按确认键切换启动时的更新检查。";
            case 13: return "调整主题模式、主题色和字体缩放。";
            case 14: return "调整栏目顺序、显示状态和启动页。";
            case 24: return "在下一个视频中继续使用上次选择的播放倍速。";
            default: return "按确认键进入，按返回键回到顶部分类。";
        }
    }

    private void choose() {
        if(state.row<0) { state.select(state.remembered[state.tab]); paint(); return; }
        // The submenu draws over this panel. Returning from it replaces the
        // panel with fresh labels while retaining the selected row.
        action.pick(state.active());
    }

    private void back() {
        if(state.row>=0) { state.select(-1); paint(); }
        else cancel();
    }

    private int pendingBack=KeyEvent.KEYCODE_UNKNOWN;

    @Override public void onWindowFocusChanged(boolean focused) {
        super.onWindowFocusChanged(focused);
        pendingBack=KeyEvent.KEYCODE_UNKNOWN;
        // A child may simply dismiss instead of invoking its return callback.
        if(focused && isShowing() && lastTab>=0)
            (state.row<0?tabs[state.tab]:rows[state.row]).requestFocus();
    }

    @Override public boolean dispatchKeyEvent(KeyEvent e) {
        int key=e.getKeyCode();
        if(Tv.back(key)) {
            // Never consume a held key's release as a second back after a child closes.
            if(e.getAction()==KeyEvent.ACTION_DOWN && e.getRepeatCount()==0) pendingBack=key;
            if(e.getAction()==KeyEvent.ACTION_UP) {
                if(pendingBack==key && !e.isCanceled()) back();
                pendingBack=KeyEvent.KEYCODE_UNKNOWN;
            }
            return true;
        }
        if(!Tv.arrow(key) && !Tv.ok(key)) return super.dispatchKeyEvent(e);
        if(e.getAction()!=KeyEvent.ACTION_DOWN) return true;
        if(Tv.ok(key)) { if(e.getRepeatCount()==0) choose(); return true; }
        if(key==KeyEvent.KEYCODE_DPAD_LEFT && state.tab==0 && state.row<0) {
            if(e.getRepeatCount()==0) cancel();
            return true;
        }
        if(key==KeyEvent.KEYCODE_DPAD_LEFT || key==KeyEvent.KEYCODE_DPAD_RIGHT) {
            state.move(key==KeyEvent.KEYCODE_DPAD_LEFT?-1:1);
        } else if(key==KeyEvent.KEYCODE_DPAD_UP) state.select(state.row-1);
        else state.select(state.row<0?state.remembered[state.tab]:state.row+1);
        if(lastTab!=state.tab || lastRow!=state.row) paint();
        return true;
    }
}
