package com.example.piliplus.tv.legacy;

import android.app.*;
import android.content.Intent;
import android.graphics.*;
import android.net.Uri;
import android.widget.ImageView;
import java.io.*;
import java.util.concurrent.ExecutorService;
import okhttp3.*;
import org.json.JSONObject;

final class AvatarEditor {
    static final int PICK=5708;
    private final Activity host;
    private final Tv tv;
    private final ExecutorService workers;
    private final Transport net=new Transport();
    private Account.Login owner;
    private Runnable back;
    private boolean closed;

    AvatarEditor(Activity host,Tv tv,ExecutorService workers) {
        this.host=host; this.tv=tv; this.workers=workers;
    }

    void pick(Runnable exit) {
        owner=Account.currentLogin();
        if(owner==null || !owner.writable()) { tv.note("请重新扫码登录"); exit.run(); return; }
        back=exit;
        Intent intent=new Intent(Intent.ACTION_GET_CONTENT).setType("image/*").addCategory(Intent.CATEGORY_OPENABLE);
        try { host.startActivityForResult(intent,PICK); }
        catch(RuntimeException unavailable) { finish("没有可用的图片选择器"); }
    }

    void close() { closed=true; net.cancel(); back=null; owner=null; }

    private void finish(String message) {
        Runnable exit=back;
        back=null; owner=null;
        if(exit==null || closed || host.isFinishing()) return;
        if(message!=null) tv.note(message);
        exit.run();
    }

    static int sample(int w,int h) throws IOException {
        if(w<1 || h<1 || w>16384 || h>16384) throw new IOException();
        int step=1;
        while(Math.max(w,h)/step>1024) step*=2;
        return step;
    }

    private Bitmap decode(Uri uri) throws IOException {
        byte[] raw;
        try(InputStream in=host.getContentResolver().openInputStream(uri)) {
            if(in==null) throw new IOException();
            raw=Transport.bounded(in,4*1024*1024);
        }
        BitmapFactory.Options opts=new BitmapFactory.Options();
        opts.inJustDecodeBounds=true;
        BitmapFactory.decodeByteArray(raw,0,raw.length,opts);
        opts.inSampleSize=sample(opts.outWidth,opts.outHeight);
        opts.inJustDecodeBounds=false;
        Bitmap src=BitmapFactory.decodeByteArray(raw,0,raw.length,opts);
        if(src==null) throw new IOException();
        int w=src.getWidth(),h=src.getHeight(),side=Math.min(w,h),x=(w-side)/2,y=(h-side)/2;
        Bitmap square=Bitmap.createBitmap(400,400,Bitmap.Config.ARGB_8888);
        Canvas canvas=new Canvas(square);
        canvas.drawColor(Color.WHITE);
        canvas.drawBitmap(src,new Rect(x,y,x+side,y+side),new Rect(0,0,400,400),new Paint(Paint.FILTER_BITMAP_FLAG));
        src.recycle();
        return square;
    }

    void receive(int result,Intent intent) {
        if(back==null || closed) return;
        Uri uri=intent==null?null:intent.getData();
        if(result!=Activity.RESULT_OK || uri==null) { finish(null); return; }
        if(!"content".equals(uri.getScheme())) { finish("请从系统文件选择器选取图片"); return; }
        AlertDialog busy=busy("正在读取图片");
        busy.setCancelable(true);
        busy.setCanceledOnTouchOutside(false);
        busy.setOnCancelListener(dialog->finish(null));
        workers.execute(()->{
            try {
                Bitmap picture=decode(uri);
                host.runOnUiThread(()->{
                    if(closed || host.isFinishing() || !busy.isShowing()) return;
                    busy.dismiss();
                    if(owner!=Account.currentLogin()) { finish("账号已变化"); return; }
                    preview(picture);
                });
            } catch(Exception | OutOfMemoryError failed) {
                host.runOnUiThread(()->{ if(!closed && busy.isShowing()) { busy.dismiss(); finish("无法读取，请选择 4 MB 以内的小图"); } });
            }
        });
    }

    private void preview(Bitmap picture) {
        ImageView image=new ImageView(host);
        image.setImageBitmap(picture);
        image.setAdjustViewBounds(true);
        image.setMaxHeight(tv.px(260));
        AlertDialog preview=new AlertDialog.Builder(host).setView(image)
            .setTitle("修改头像 · UID "+owner.uid)
            .setNegativeButton("取消",(dialog,i)->finish(null))
            .setNeutralButton("旋转 90°",null)
            .setPositiveButton("确认上传",(dialog,i)->upload(picture)).create();
        preview.setOnCancelListener(dialog->finish(null));
        tv.show(preview);
        preview.getButton(AlertDialog.BUTTON_NEGATIVE).requestFocus();
        preview.getButton(AlertDialog.BUTTON_NEUTRAL).setOnClickListener(v->{
            Matrix matrix=new Matrix();
            matrix.postRotate(90);
            try {
                Bitmap rotated=Bitmap.createBitmap(picture,0,0,400,400,matrix,false);
                new Canvas(picture).drawBitmap(rotated,0,0,null);
                rotated.recycle();
                image.invalidate();
            } catch(OutOfMemoryError error) { tv.note("内存不足，无法旋转"); }
        });
    }

    private AlertDialog busy(String text) {
        AlertDialog dialog=new AlertDialog.Builder(host).setMessage(text).setCancelable(false).create();
        tv.show(dialog);
        return dialog;
    }

    static Request request(Account.Login login,byte[] jpeg) throws IOException {
        if(login==null || !login.writable() || login.uid<=0 || jpeg.length==0) throw new IOException();
        MultipartBody body=new MultipartBody.Builder().setType(MultipartBody.FORM)
            .addFormDataPart("dopost","save").addFormDataPart("DisplayRank","10000")
            .addFormDataPart("face","avatar.jpg",RequestBody.create(MediaType.parse("image/jpeg"),jpeg)).build();
        return Transport.request("https://api.bilibili.com/x/member/web/face/update?csrf="+login.csrf)
            .header("Cookie","SESSDATA="+login.session.value()+"; bili_jct="+login.csrf)
            .header("Referer","https://account.bilibili.com/").post(body).build();
    }

    private void upload(Bitmap picture) {
        Account.Login login=owner;
        AlertDialog busy=busy("正在上传头像");
        workers.execute(()->{
            String status="上传结果未知，请先核对账号头像";
            try {
                ByteArrayOutputStream out=new ByteArrayOutputStream();
                if(!picture.compress(Bitmap.CompressFormat.JPEG,90,out)) throw new IOException();
                if(login!=Account.currentLogin()) throw new IOException();
                Call call=net.start(request(login,out.toByteArray()),15);
                try(Response response=call.execute()) {
                    if(!response.isSuccessful() || response.body()==null) throw new IOException();
                    JSONObject json=new JSONObject(new String(Transport.bounded(response.body().byteStream(),65536),"UTF-8"));
                    int code=json.getInt("code");
                    status=code==0?"头像已提交":"修改头像失败（"+code+"）";
                } finally { net.finished(call); }
            } catch(Exception | OutOfMemoryError ignored) {}
            String message=status;
            host.runOnUiThread(()->{ if(!closed) { busy.dismiss(); finish(login==Account.currentLogin()?message:"账号已变化"); } });
        });
    }
}
