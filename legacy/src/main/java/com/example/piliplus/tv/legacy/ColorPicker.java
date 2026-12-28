package com.example.piliplus.tv.legacy;

import android.app.Activity;
import android.app.Dialog;
import android.graphics.*;
import android.graphics.drawable.ColorDrawable;
import android.view.*;
import android.widget.LinearLayout;
import android.widget.TextView;

final class ColorPicker extends View {
    private final float[] hsv = new float[3];
    private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final TextView preview;
    private final Tv tv;
    private Shader wheel, saturation;

    private ColorPicker(Activity host,Tv tv,int color,TextView preview) {
        super(host);
        this.tv = tv;
        this.preview = preview;
        Color.colorToHSV(color,hsv);
        refresh();
    }

    private void refresh() {
        int color = Color.HSVToColor(hsv);
        tv.paint(preview,color,10);
        preview.setTextColor(Color.red(color)*299 + Color.green(color)*587 + Color.blue(color)*114 >
                144000 ? Color.BLACK : Color.WHITE);
        preview.setText(String.format(java.util.Locale.US,"#%06X    亮度 %d%%", color & 0xffffff,Math.round(hsv[2]*100)));
        invalidate();
    }

    @Override protected void onSizeChanged(int w,int h,int oldW,int oldH) {
        float x=w/2f,y=h/2f;
        // Draw the gradients separately for older hardware renderers.
        wheel = new SweepGradient(x,y,new int[]{Color.RED,Color.YELLOW,Color.GREEN,
                Color.CYAN,Color.BLUE,Color.MAGENTA,Color.RED},null);
        saturation = new RadialGradient(x,y,Math.max(1f,y*.91f),Color.WHITE,
                0x00ffffff,Shader.TileMode.CLAMP);
    }

    @Override protected void onDraw(Canvas canvas) {
        float x=getWidth()/2f,y=getHeight()/2f,r=y*.91f;
        paint.setStyle(Paint.Style.FILL);
        paint.setShader(wheel);
        canvas.drawCircle(x,y,r,paint);
        paint.setShader(saturation);
        canvas.drawCircle(x,y,r,paint);
        paint.setShader(null);
        paint.setColor(Color.argb(Math.round((1-hsv[2])*255),0,0,0));
        canvas.drawCircle(x,y,r,paint);
        double angle = Math.toRadians(hsv[0]);
        float a=x+(float)Math.cos(angle)*r*hsv[1], b=y+(float)Math.sin(angle)*r*hsv[1];
        paint.setStyle(Paint.Style.STROKE);
        paint.setColor(Color.BLACK);
        paint.setStrokeWidth(tv.px(5));
        canvas.drawCircle(a,b,tv.px(9),paint);
        paint.setColor(Color.WHITE);
        paint.setStrokeWidth(tv.px(2));
        canvas.drawCircle(a,b,tv.px(9),paint);
    }

    @Override public boolean performClick() {
        super.performClick();
        announceColor();
        return true;
    }

    private void announceColor() { setContentDescription(preview.getText()); }

    @Override public boolean onTouchEvent(MotionEvent event) {
        if (event.getActionMasked() == MotionEvent.ACTION_CANCEL) return true;
        float x=event.getX()-getWidth()/2f, y=event.getY()-getHeight()/2f;
        hsv[0]=(float)(Math.toDegrees(Math.atan2(y,x))+360)%360;
        hsv[1]=Math.min(1f,(float)Math.hypot(x,y)/(getHeight()*.455f));
        refresh();
        if (event.getActionMasked() == MotionEvent.ACTION_UP) performClick();
        return true;
    }

    static void show(Activity host,Tv tv,int color,Tv.Choice save,Runnable cancel) {
        Dialog dialog = new Dialog(host);
        dialog.requestWindowFeature(Window.FEATURE_NO_TITLE);
        dialog.getWindow().setBackgroundDrawable(new ColorDrawable(Color.TRANSPARENT));
        LinearLayout panel=tv.line(true);
        int p=tv.px(22);
        panel.setPadding(p,p,p,p);
        tv.paint(panel,tv.theme.panel,16);
        TextView preview=tv.label("",23,Color.WHITE,true);
        preview.setGravity(Gravity.CENTER);
        ColorPicker picker=new ColorPicker(host,tv,color,preview);
        panel.addView(tv.label("自定义颜色",28,tv.theme.text,true),Tv.FILL,tv.px(52));
        panel.addView(picker,Tv.FILL,tv.px(312));
        panel.addView(preview,Tv.FILL,tv.px(52));
        TextView hint=tv.label("左右调色相，上下调饱和度，菜单键切换亮度。确定或点击色块保存。",19,tv.theme.muted,false);
        hint.setMaxLines(2);
        panel.addView(hint,Tv.FILL,tv.px(76));
        Runnable commit=() -> { dialog.dismiss(); save.pick(Color.HSVToColor(picker.hsv)); };
        preview.setOnClickListener(v -> commit.run());
        preview.setFocusable(false);
        dialog.setContentView(panel);
        dialog.setOnCancelListener(d -> cancel.run());
        dialog.setOnKeyListener((d,key,event) -> {
            if (!Tv.arrow(key) && !Tv.ok(key) && key != KeyEvent.KEYCODE_MENU && !Tv.back(key)) return false;
            if (event.getAction() != KeyEvent.ACTION_DOWN) return true;
            float[] h=picker.hsv;
            if (Tv.arrow(key)) {
                if (key == KeyEvent.KEYCODE_DPAD_LEFT || key == KeyEvent.KEYCODE_DPAD_RIGHT)
                    h[0]=(h[0]+(key == KeyEvent.KEYCODE_DPAD_LEFT ? 355 : 5))%360;
                else h[1]=Math.max(0f,Math.min(1f,h[1]+(key == KeyEvent.KEYCODE_DPAD_UP ? .05f : -.05f)));
            } else if (event.getRepeatCount() > 0) return true;
            else if (key == KeyEvent.KEYCODE_MENU) h[2]=h[2]>=.95f ? .2f : Math.min(1f,h[2]+.1f);
            else if (Tv.ok(key)) { commit.run(); return true; }
            else { dialog.cancel(); return true; }
            picker.refresh();
            return true;
        });
        tv.show(dialog);
        dialog.getWindow().setLayout(tv.px(700),Tv.WRAP);
    }
}
