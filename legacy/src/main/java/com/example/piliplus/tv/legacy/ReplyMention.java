package com.example.piliplus.tv.legacy;

import android.text.Spanned;
import android.text.TextPaint;
import android.text.style.CharacterStyle;
import java.util.LinkedHashMap;
import java.util.Map;

/** Span survives the editor -> confirmation -> continue editing round trip. */
final class ReplyMention extends CharacterStyle {
    final String name;
    final long uid;
    ReplyMention(String name,long uid) { this.name=name; this.uid=uid; }

    @Override public void updateDrawState(TextPaint paint) { paint.setUnderlineText(true); }

    static boolean intact(String body,int start,int end,String name) {
        return start>=0 && end<=body.length() && end-start==name.length()+1 &&
                body.startsWith("@"+name,start) &&
                (end==body.length() || Character.isWhitespace(body.charAt(end)));
    }

    static Map<String,Long> selected(CharSequence text) {
        Map<String,Long> names=new LinkedHashMap<>();
        if(!(text instanceof Spanned)) return names;
        Spanned rich=(Spanned)text;
        String body=text.toString();
        for(ReplyMention m:rich.getSpans(0,text.length(),ReplyMention.class)) {
            if(!intact(body,rich.getSpanStart(m),rich.getSpanEnd(m),m.name)) continue;
            Long prev=names.get(m.name);
            names.put(m.name,prev==null || prev==m.uid?m.uid:0L);
        }
        return names;
    }
}
