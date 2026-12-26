package com.example.piliplus.tv.legacy;

import android.content.Context;
import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.graphics.Rect;
import android.view.View;

/**
 * For older compositors that can show UI but lose CPU-written
 * SurfaceView buffers. The decoder writes only to the back buffer. This
 * path uses a software Canvas, so onDraw has consumed a frame on return.
 */
final class BitmapVideo extends View {
    private final Paint paint = new Paint(Paint.FILTER_BITMAP_FLAG);
    private final Rect dest = new Rect();
    private Bitmap front, back;

    BitmapVideo(Context context) {
        super(context);
        setLayerType(View.LAYER_TYPE_SOFTWARE, null);
    }

    // Called from the native decoder, one owner per playback.
    private synchronized Bitmap obtain(int w, int h) {
        if (back == null || back.getWidth() != w || back.getHeight() != h)
            back = Bitmap.createBitmap(w, h, Bitmap.Config.RGB_565);
        return back;
    }

    private synchronized void publish() {
        Bitmap last = front;
        front = back;
        back = last;
        postInvalidate();
    }

    @Override protected synchronized void onDraw(Canvas canvas) {
        if (front == null) return;
        dest.set(0, 0, getWidth(), getHeight());
        canvas.drawBitmap(front, null, dest, paint);
    }
}
