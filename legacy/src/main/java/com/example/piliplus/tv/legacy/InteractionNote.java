package com.example.piliplus.tv.legacy;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.graphics.Path;
import android.view.Gravity;
import android.view.View;
import android.view.animation.Animation;
import android.view.animation.OvershootInterpolator;
import android.view.animation.ScaleAnimation;
import android.widget.LinearLayout;
import android.widget.TextView;
import android.widget.Toast;

/** Foreground-only confirmation. Does not create another focusable TV window. */
final class InteractionNote extends View {
    private static final int HEART=0, COIN=1, STAR=2;
    private final Paint ink=new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Path path=new Path();
    private final int symbol,delay;

    @SuppressWarnings("deprecation")
    static Toast create(Tv tv,Context host,VideoAction.Kind kind,String message) {
        LinearLayout box=tv.line(false);
        box.setPadding(tv.px(20),tv.px(14),tv.px(24),tv.px(14));
        tv.paint(box,tv.theme.panel,32);
        boolean triple=kind==VideoAction.Kind.TRIPLE;
        int count=triple?3:kind==VideoAction.Kind.TWO?2:1;
        for(int i=0;i<count;i++) {
            View badge=!triple && i==0?new InteractionNote(host):new InteractionNote(host,triple?i:COIN,i*105);
            box.addView(badge,tv.px(44),tv.px(44));
        }
        TextView caption=tv.label(message,23,tv.theme.text,true);
        caption.setPadding(tv.px(14),0,0,0);
        caption.setMaxWidth(tv.px(780));
        caption.setMaxLines(2);
        box.addView(caption,Tv.WRAP,Tv.WRAP);
        Toast toast=new Toast(host);
        toast.setDuration(Toast.LENGTH_SHORT);
        toast.setGravity(Gravity.BOTTOM|Gravity.CENTER_HORIZONTAL,0,tv.px(56));
        toast.setView(box);
        return toast;
    }

    public InteractionNote(Context context) { this(context,COIN,0); }

    private InteractionNote(Context context,int symbol,int delay) {
        super(context);
        this.symbol=symbol;
        this.delay=delay;
        if(symbol==HEART) {
            path.moveTo(22,39);
            path.cubicTo(18,35,3,25,3,15);
            path.cubicTo(3,4,16,1,22,11);
            path.cubicTo(28,1,41,4,41,15);
            path.cubicTo(41,25,26,35,22,39);
        } else if(symbol==STAR) {
            for(int i=0;i<10;i++) {
                double angle=Math.PI*(i/5.0-.5);
                int radius=i%2==0?20:10;
                float x=22+(float)Math.cos(angle)*radius,y=23+(float)Math.sin(angle)*radius;
                if(i==0) path.moveTo(x,y); else path.lineTo(x,y);
            }
        }
        path.close();
    }

    @Override protected void onAttachedToWindow() {
        super.onAttachedToWindow();
        ScaleAnimation pop=new ScaleAnimation(.1f,1,.1f,1,
                Animation.RELATIVE_TO_SELF,.5f,Animation.RELATIVE_TO_SELF,.5f);
        pop.setInterpolator(new OvershootInterpolator(1.8f));
        pop.setStartOffset(delay);
        pop.setDuration(350);
        startAnimation(pop);
    }

    @Override protected void onDraw(Canvas c) {
        c.save();
        c.scale(getWidth()/44f,getHeight()/44f);
        if(symbol==COIN) {
            ink.setColor(0xffbd660b);
            c.drawCircle(22,23,18,ink);
            ink.setColor(0xffffc34e);
            c.drawCircle(22,21,18,ink);
            ink.setColor(0xffffe89a);
            c.drawCircle(22,21,14,ink);
            ink.setColor(0xff944710);
            ink.setTextAlign(Paint.Align.CENTER);
            ink.setFakeBoldText(true);
            ink.setTextSize(19);
            c.drawText("币",22,28,ink);
        } else {
            ink.setColor(symbol==HEART?0xfffe587c:0xff40b8f5);
            c.drawPath(path,ink);
        }
        c.restore();
    }
}
