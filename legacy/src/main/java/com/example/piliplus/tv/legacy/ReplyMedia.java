package com.example.piliplus.tv.legacy;

import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.graphics.drawable.BitmapDrawable;
import android.text.SpannableString;
import android.text.style.ImageSpan;
import android.widget.TextView;
import java.util.concurrent.*;
import java.util.*;

final class ReplyMedia {
    private static final ExecutorService pool=Executors.newFixedThreadPool(2);
    private final Transport net=new Transport();
    private final Map<String,Bitmap> cache=new HashMap<>();
    private final Set<String> started=new HashSet<>();
    private final Map<TextView,ReplyPage.Post> bound=new WeakHashMap<>();

    void close() { net.cancel(); bound.clear(); cache.clear(); }

    static int sample(int w,int h,int edge) {
        int scale=1;
        while(w/scale>edge || h/scale>edge) scale*=2;
        return scale;
    }

    private static Bitmap load(Transport net,String src,boolean icon) {
        int edge=icon?80:Runtime.getRuntime().maxMemory()<=32L*1024*1024?800:1440;
        for(int pass=0;pass<2 && !net.closed();pass++) {
            try {
                String url=pass==0 ? src+"@"+edge+"w"+(icon?".png":".jpg") : src;
                byte[] bytes=net.read(url,icon?128*1024:2*1024*1024,9,false);
                BitmapFactory.Options o=new BitmapFactory.Options();
                o.inJustDecodeBounds=true;
                BitmapFactory.decodeByteArray(bytes,0,bytes.length,o);
                if(o.outWidth<1 || o.outHeight<1 || o.outWidth>32768 || o.outHeight>32768) continue;
                o.inSampleSize=sample(o.outWidth,o.outHeight,edge);
                o.inJustDecodeBounds=false;
                if(!icon) o.inPreferredConfig=Bitmap.Config.RGB_565;
                Bitmap b=BitmapFactory.decodeByteArray(bytes,0,bytes.length,o);
                if(b!=null) return b;
            } catch(OutOfMemoryError low) { return null; }
            catch(Exception ignored) {}
        }
        return null;
    }

    void icon(android.widget.ImageView view,String src) {
        view.setTag(src);
        view.setImageBitmap(cache.get(src));
        if(cache.containsKey(src)) return;
        pool.execute(()->{
            if(net.closed()) return;
            Bitmap bitmap=load(net,src,true);
            if(bitmap!=null && !net.closed()) view.post(()->{
                if(net.closed()) return;
                cache.put(src,bitmap);
                if(src.equals(view.getTag())) view.setImageBitmap(bitmap);
            });
        });
    }

    Bitmap cached(String src) { return cache.get(src); }

    void bind(TextView view,ReplyPage.Post post) {
        bound.remove(view);
        if(post==null || post.emoji.isEmpty()) return;
        bound.put(view,post);
        for(String src:post.emoji.values()) {
            if(started.size()>=48 || !started.add(src)) continue;
            pool.execute(()->{
                if(net.closed()) return;
                Bitmap icon=load(net,src,true);
                if(icon!=null && !net.closed()) view.post(()->{
                    if(net.closed()) return;
                    cache.put(src,icon);
                    for(TextView v:new ArrayList<>(bound.keySet())) {
                        ReplyPage.Post p=bound.get(v);
                        if(p!=null && p.emoji.containsValue(src)) render(v,p);
                    }
                });
            });
        }
        render(view,post);
    }

    private void render(TextView view,ReplyPage.Post p) {
        String raw=view.getText().toString();
        SpannableString rich=new SpannableString(raw);
        int size=Math.max(1,(int)view.getTextSize());
        int spans=0;
        for(Map.Entry<String,String> pair:p.emoji.entrySet()) {
            Bitmap bitmap=cache.get(pair.getValue());
            if(bitmap==null) continue;
            String token=pair.getKey();
            for(int i=raw.indexOf(token);i>=0 && spans<100;i=raw.indexOf(token,i+token.length())) {
                BitmapDrawable icon=new BitmapDrawable(view.getResources(),bitmap);
                icon.setBounds(0,0,size,size);
                rich.setSpan(new ImageSpan(icon,ImageSpan.ALIGN_BASELINE),i,i+token.length(),33);
                spans++;
            }
        }
        view.setText(rich);
    }

    static final class Gallery {
        private final android.widget.ImageView image;
        private final TextView hint;
        private final List<String> urls;
        private Transport active;
        int at;
        boolean zoom;
        float x,y;

        void confirm() {
            if(image.getDrawable()==null) { show(at); return; }
            zoom=!zoom;
            x=0;
            y=Float.MAX_VALUE;
            if(zoom) move(0,0);
            else image.setScaleType(android.widget.ImageView.ScaleType.FIT_CENTER);
            caption();
        }

        void caption() {
            hint.setText((at+1)+" / "+urls.size()+(zoom?"    方向键移动    确定还原":"    左右切图    确定放大    返回上一页"));
        }

        static float clamp(float value,float extent) {
            float limit=Math.max(0,extent/2);
            return Math.max(-limit,Math.min(limit,value));
        }

        void move(int dx,int dy) {
            if(!zoom || image.getDrawable()==null) return;
            float w=image.getWidth(), h=image.getHeight();
            float iw=image.getDrawable().getIntrinsicWidth(), ih=image.getDrawable().getIntrinsicHeight();
            if(iw<=0 || ih<=0 || w<=0 || h<=0) return;
            float scale=Math.min(w/iw,h/ih)*3;
            x=clamp(x+dx*w*.25f,iw*scale-w);
            y=clamp(y+dy*h*.35f,ih*scale-h);
            android.graphics.Matrix matrix=new android.graphics.Matrix();
            matrix.setScale(scale,scale);
            matrix.postTranslate((w-iw*scale)/2+x,(h-ih*scale)/2+y);
            image.setScaleType(android.widget.ImageView.ScaleType.MATRIX);
            image.setImageMatrix(matrix);
        }
        Gallery(android.widget.ImageView image,TextView hint,List<String> urls) {
            this.image=image; this.hint=hint; this.urls=urls;
        }
        void close() { if(active!=null) active.cancel(); image.setImageDrawable(null); }
        void show(int index) {
            close();
            zoom=false;
            image.setScaleType(android.widget.ImageView.ScaleType.FIT_CENTER);
            at=(index+urls.size())%urls.size();
            String title=(at+1)+" / "+urls.size()+"    ";
            hint.setText(title+"正在加载…");
            Transport task=active=new Transport();
            String src=urls.get(at);
            pool.execute(()->{
                Bitmap b=load(task,src,false);
                if(!task.closed()) hint.post(()->{
                    if(task.closed() || task!=active) return;
                    image.setImageBitmap(b);
                    if(b==null) hint.setText(title+"加载失败，确定重试"); else caption();
                });
            });
        }
    }
}
