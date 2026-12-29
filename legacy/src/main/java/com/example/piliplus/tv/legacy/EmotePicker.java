package com.example.piliplus.tv.legacy;

import android.app.Dialog;
import android.content.Context;
import android.graphics.drawable.BitmapDrawable;
import android.text.Editable;
import android.text.Spanned;
import android.text.style.ImageSpan;
import android.view.*;
import android.widget.*;
import java.util.*;
import org.json.*;

final class EmotePicker {
    static final int COLUMNS=6, SIZE=COLUMNS*4;

    // Move from the actual bottom row, including a short final row.
    static int pagerStep(int item,int count,int page,int pages) {
        if(pages<2 || item<0 || item>=count || item/COLUMNS!=(count-1)/COLUMNS) return 0;
        if(page==0) return 1;
        if(page==pages-1) return -1;
        return item%COLUMNS<COLUMNS/2?-1:1;
    }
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

    static void choose(Tv tv,EditText field,List<EmotePicker> packs,int selected,ReplyMedia media) {
        String[] labels=new String[packs.size()];
        for(int i=0;i<labels.length;i++) {
            EmotePicker p=packs.get(i);
            labels[i]=p.name+"    "+p.icons.size()+" 个";
        }
        tv.menu("表情","选择表情包，返回继续编辑",labels,selected,
                i->packs.get(i).grid(tv,field,()->choose(tv,field,packs,i,media),media),field::requestFocus);
    }

    static boolean fits(int length,int from,int to,int token) {
        return from>=0 && to>=from && to<=length && length-(to-from)+token<=1000;
    }

    static boolean matches(CharSequence draft,int start,int end,String token) {
        return start>=0 && end<=draft.length() && end-start==token.length() &&
                token.contentEquals(draft.subSequence(start,end));
    }

    private void insert(Tv tv,EditText field,Icon icon,ReplyMedia media) {
        int a=field.getSelectionStart(), b=field.getSelectionEnd();
        int from=Math.min(a,b), to=Math.max(a,b);
        Editable draft=field.getText();
        if(!fits(draft.length(),from,to,icon.text.length())) { tv.note("剩余字数不足"); return; }
        draft.replace(from,to,icon.text);
        int end=from+icon.text.length();
        // The grid may be dismissed before a slow thumbnail arrives. Keep
        // following the inserted token through edits, never replace other text.
        Object marker=new android.text.NoCopySpan.Concrete();
        draft.setSpan(marker,from,end,Spanned.SPAN_EXCLUSIVE_EXCLUSIVE);
        media.whenReady(icon.url,bitmap->{
            int start=draft.getSpanStart(marker),stop=draft.getSpanEnd(marker);
            draft.removeSpan(marker);
            if(bitmap==null || field.getText()!=draft || !matches(draft,start,stop,icon.text)) return;
            BitmapDrawable drawable=new BitmapDrawable(field.getResources(),bitmap);
            int size=(int)field.getTextSize();
            drawable.setBounds(0,0,size,size);
            draft.setSpan(new ImageSpan(drawable,ImageSpan.ALIGN_BASELINE),start,stop,Spanned.SPAN_EXCLUSIVE_EXCLUSIVE);
        });
        field.requestFocus();
        field.setSelection(end);
    }

    private void grid(Tv tv,EditText field,Runnable back,ReplyMedia media) {
        Context host=field.getContext();
        Dialog dialog=new Dialog(host);
        dialog.requestWindowFeature(Window.FEATURE_NO_TITLE);
        LinearLayout panel=tv.line(true);
        panel.setBackgroundColor(tv.theme.panel);
        int pad=tv.px(18);
        panel.setPadding(pad,pad,pad,pad);
        int pages=(icons.size()+SIZE-1)/SIZE;
        TextView header=tv.label("",21,tv.theme.accent,true);
        panel.addView(header,Tv.FILL,tv.px(48));
        Button previous=new Button(host),next=new Button(host);
        GridView grid=new GridView(host);
        grid.setNumColumns(COLUMNS);
        grid.setSelector(tv.shape(tv.theme.selector,10));
        grid.setCacheColorHint(0);
        // Retain the same window while paging so fast remote presses are not
        // delivered to the editor behind the grid during a dialog transition.
        class Pages extends BaseAdapter {
            int page,last;
            void select(int target) {
                if(target<0 || target>=pages) return;
                page=target;
                last=0;
                header.setText(pages>1?host.getString(R.string.emote_page,name,page+1,pages):
                        host.getString(R.string.emote_pack,name));
                notifyDataSetChanged();
                grid.requestFocus();
                grid.setSelection(0);
                previous.setEnabled(page>0);
                previous.setFocusable(page>0);
                next.setEnabled(page+1<pages);
                next.setFocusable(page+1<pages);
            }
            public int getCount(){ return Math.min(SIZE,icons.size()-page*SIZE); }
            public Icon getItem(int i){ return icons.get(page*SIZE+i); }
            public long getItemId(int i){ return page*SIZE+i; }
            public View getView(int i,View old,ViewGroup parent) {
                LinearLayout cell=(LinearLayout)old;
                if(cell==null) {
                    cell=tv.line(true);
                    ImageView image=new ImageView(host);
                    image.setPadding(0,tv.px(6),0,0);
                    cell.addView(image,Tv.FILL,tv.px(68));
                    TextView caption=tv.label("",17,tv.theme.text,false);
                    caption.setGravity(Gravity.CENTER);
                    caption.setSingleLine(true);
                    caption.setEllipsize(android.text.TextUtils.TruncateAt.MIDDLE);
                    cell.addView(caption,Tv.FILL,tv.px(34));
                }
                Icon icon=getItem(i);
                media.icon((ImageView)cell.getChildAt(0),icon.url);
                ((TextView)cell.getChildAt(1)).setText(icon.text);
                return cell;
            }
        }
        Pages adapter=new Pages();
        grid.setAdapter(adapter);
        grid.setOnItemClickListener((parent,v,i,id)->{
            if(i<0 || i>=adapter.getCount() || id!=adapter.getItemId(i)) return;
            Icon icon=adapter.getItem(i);
            insert(tv,field,icon,media);
            dialog.dismiss();
        });
        panel.addView(grid,Tv.FILL,tv.px(412));
        if(pages>1) {
            LinearLayout buttons=tv.line(false);
            for(int step:new int[]{-1,1}) {
                Button button=step<0?previous:next;
                button.setText(step<0?"上一页":"下一页");
                button.setOnClickListener(v->adapter.select(adapter.page+step));
                button.setOnKeyListener((v,key,event)->{
                    if(key!=KeyEvent.KEYCODE_DPAD_UP) return false;
                    if(event.getAction()==KeyEvent.ACTION_DOWN) {
                        grid.requestFocus();
                        grid.setSelection(adapter.last);
                    }
                    return true;
                });
                buttons.addView(button,Tv.flex(false));
            }
            grid.setOnKeyListener((v,key,event)->{
                if(key!=KeyEvent.KEYCODE_DPAD_DOWN || event.getAction()!=KeyEvent.ACTION_DOWN) return false;
                int item=grid.getSelectedItemPosition();
                int step=pagerStep(item,adapter.getCount(),adapter.page,pages);
                if(step==0) return false;
                adapter.last=item;
                return (step<0?previous:next).requestFocus();
            });
            dialog.setOnKeyListener((d,key,event)->{
                if(key!=KeyEvent.KEYCODE_PAGE_UP && key!=KeyEvent.KEYCODE_PAGE_DOWN) return false;
                Button target=key==KeyEvent.KEYCODE_PAGE_UP?previous:next;
                if(event.getAction()==KeyEvent.ACTION_UP && !event.isCanceled() && target.isEnabled())
                    target.performClick();
                return true;
            });
            panel.addView(buttons,Tv.FILL,tv.px(68));
        }
        adapter.select(0);
        dialog.setContentView(panel);
        dialog.setOnCancelListener(d->back.run());
        tv.show(dialog);
        dialog.getWindow().setLayout(tv.px(900),Tv.WRAP);
        grid.requestFocus();
        grid.setSelection(0);
    }
}
