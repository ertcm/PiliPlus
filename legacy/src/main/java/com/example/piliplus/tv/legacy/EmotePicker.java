package com.example.piliplus.tv.legacy;

import android.app.Dialog;
import android.content.Context;
import android.graphics.Bitmap;
import android.graphics.drawable.BitmapDrawable;
import android.text.Editable;
import android.text.Spanned;
import android.text.style.ImageSpan;
import android.view.*;
import android.widget.*;
import java.util.*;
import org.json.*;

final class EmotePicker {
    static final int SIZE=24;
    static final class Icon {
        final String text,url;
        Icon(String text,String url) { this.text=text; this.url=url; }
    }
    final String name;
    final List<Icon> icons=new ArrayList<>();
    EmotePicker(String name) { this.name=name; }

    static List<EmotePicker> parse(JSONObject data) {
        List<EmotePicker> result=new ArrayList<>();
        JSONArray packs=data.optJSONArray("packages");
        if(packs==null) return result;
        for(int i=0;i<packs.length() && result.size()<50;i++) {
            JSONObject pack=packs.optJSONObject(i);
            if(pack==null) continue;
            JSONArray rows=pack.optJSONArray("emote");
            if(rows==null) continue;
            String name=Video.clean(pack.optString("text"));
            EmotePicker group=new EmotePicker(name.isEmpty()?"表情":name);
            HashSet<String> tokens=new HashSet<>();
            for(int j=0;j<rows.length() && group.icons.size()<300;j++) {
                JSONObject row=rows.optJSONObject(j);
                if(row==null) continue;
                String text=row.optString("text").trim();
                String src=ReplyPage.Post.image(row.optString("url"));
                if(src!=null && !text.isEmpty() && text.length()<=64 && tokens.add(text))
                    group.icons.add(new Icon(text,src));
            }
            if(!group.icons.isEmpty()) result.add(group);
        }
        return result;
    }

    static List<EmotePicker> fetch(Catalog c) throws Exception {
        if(Account.loggedIn()) {
            try {
                List<EmotePicker> own=parse(c.data("emote/user/panel/web?business=reply&web_location=333.1245"));
                if(!own.isEmpty()) return own;
            } catch(Exception error) { if(c.net.closed()) throw error; }
        }
        return parse(c.data("emote/package?business=reply&ids=1,2,3,4"));
    }

    static void choose(Tv tv,EditText field,List<EmotePicker> packs,int selected) {
        String[] labels=new String[packs.size()];
        for(int i=0;i<labels.length;i++) {
            EmotePicker p=packs.get(i);
            labels[i]=p.name+"    "+p.icons.size()+" 个";
        }
        tv.menu("表情","选择表情包，返回继续编辑",labels,selected,
                i->packs.get(i).grid(tv,field,0,()->choose(tv,field,packs,i)),field::requestFocus);
    }

    static boolean fits(int length,int from,int to,int token) {
        return from>=0 && to>=from && to<=length && length-(to-from)+token<=1000;
    }

    private void insert(Tv tv,EditText field,Icon icon,Bitmap bitmap) {
        int a=field.getSelectionStart(), b=field.getSelectionEnd();
        int from=Math.min(a,b), to=Math.max(a,b);
        Editable draft=field.getText();
        if(!fits(draft.length(),from,to,icon.text.length())) { tv.note("剩余字数不足"); return; }
        draft.replace(from,to,icon.text);
        int end=from+icon.text.length();
        if(bitmap!=null) {
            BitmapDrawable drawable=new BitmapDrawable(field.getResources(),bitmap);
            int size=(int)field.getTextSize();
            drawable.setBounds(0,0,size,size);
            draft.setSpan(new ImageSpan(drawable,ImageSpan.ALIGN_BASELINE),from,end,Spanned.SPAN_EXCLUSIVE_EXCLUSIVE);
        }
        field.requestFocus();
        field.setSelection(end);
    }

    void grid(Tv tv,EditText field,int page,Runnable back) {
        Context host=field.getContext();
        Dialog dialog=new Dialog(host);
        dialog.requestWindowFeature(Window.FEATURE_NO_TITLE);
        ReplyMedia media=new ReplyMedia();
        LinearLayout panel=tv.line(true);
        panel.setBackgroundColor(tv.theme.panel);
        int pad=tv.px(18);
        panel.setPadding(pad,pad,pad,pad);
        int start=page*SIZE, pages=(icons.size()+SIZE-1)/SIZE;
        panel.addView(tv.label(name+"    "+(page+1)+" / "+pages+"    确定插入，返回换表情包",21,tv.theme.accent,true),
                Tv.FILL,tv.px(48));
        GridView grid=new GridView(host);
        grid.setNumColumns(6);
        grid.setSelector(tv.shape(tv.theme.selector,10));
        grid.setCacheColorHint(0);
        grid.setAdapter(new BaseAdapter(){
            public int getCount(){ return Math.min(SIZE,icons.size()-start); }
            public Icon getItem(int i){ return icons.get(start+i); }
            public long getItemId(int i){ return start+i; }
            public View getView(int i,View old,ViewGroup parent) {
                LinearLayout cell=(LinearLayout)old;
                if(cell==null) {
                    cell=tv.line(true);
                    ImageView image=new ImageView(host);
                    image.setPadding(0,tv.px(6),0,0);
                    cell.addView(image,Tv.FILL,tv.px(68));
                    TextView caption=tv.label("",17,tv.theme.text,false);
                    caption.setGravity(Gravity.CENTER);
                    cell.addView(caption,Tv.FILL,tv.px(34));
                }
                Icon icon=getItem(i);
                media.icon((ImageView)cell.getChildAt(0),icon.url);
                ((TextView)cell.getChildAt(1)).setText(icon.text);
                return cell;
            }
        });
        grid.setOnItemClickListener((parent,v,i,id)->{
            Icon icon=icons.get(start+i);
            insert(tv,field,icon,media.cached(icon.url));
            dialog.dismiss();
        });
        panel.addView(grid,Tv.FILL,tv.px(412));
        if(pages>1) {
            LinearLayout buttons=tv.line(false);
            for(int step:new int[]{-1,1}) {
                Button button=new Button(host);
                button.setText(step<0?"上一页":"下一页");
                button.setEnabled(page+step>=0 && page+step<pages);
                button.setOnClickListener(v->{ dialog.dismiss(); grid(tv,field,page+step,back); });
                buttons.addView(button,Tv.flex(false));
            }
            panel.addView(buttons,Tv.FILL,tv.px(68));
        }
        dialog.setContentView(panel);
        dialog.setOnCancelListener(d->back.run());
        tv.show(dialog,media::close);
        dialog.getWindow().setLayout(tv.px(900),Tv.WRAP);
        grid.requestFocus();
        grid.setSelection(0);
    }
}
