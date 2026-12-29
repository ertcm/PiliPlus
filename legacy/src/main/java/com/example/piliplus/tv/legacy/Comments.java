package com.example.piliplus.tv.legacy;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.os.SystemClock;
import android.util.Xml;
import android.view.View;

import org.xmlpull.v1.XmlPullParser;

import java.io.IOException;
import java.io.InputStream;
import org.xmlpull.v1.XmlPullParserException;
import java.util.ArrayList;
import java.util.Collections;
import java.util.List;

/** A small fixed number of lanes. Time is anchored to media position, not frames. */
final class Comments extends View {
    private static final int STAY = 3900;
    private final Paint text = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Paint edge = new Paint(Paint.ANTI_ALIAS_FLAG);
    private Row[] lanes = new Row[0], following=new Row[0];
    private final Tv tv;
    private final boolean light;
    private int active;
    private float step, baseline;
    private CommentStyle style;
    private boolean running, frameScheduled;
    private final Runnable frame = () -> {
        frameScheduled = false;
        if (running) invalidate();
    };
    private List<Row> all = Collections.emptyList();
    private int next;
    private long liveStart=-1;
    private final CommentClock clock=new CommentClock();

    void rate(int value,int position) {
        clock.rate(value,position,SystemClock.uptimeMillis());
    }

    static final class Row {
        final int start, color, mode;
        final String body;
        float width;
        int travel;
        Row(int start, int color, int mode, String body) {
            this.start = start;
            this.color = color;
            this.mode = mode;
            this.body = body;
        }
        boolean fixed() { return mode == 4 || mode == 5; }
    }

    Comments(Context host, Tv tv, Preferences prefs) {
        super(host);
        this.tv = tv;
        light = prefs.light();
        edge.setColor(0xff000000);
        edge.setStyle(Paint.Style.STROKE);
        edge.setStrokeWidth(tv.px(3));
        edge.setStrokeJoin(Paint.Join.ROUND);
        configure(prefs.commentStyle());
    }

    void configure(CommentStyle nextStyle) {
        style = nextStyle;
        text.setTextSize(tv.px(style.size));
        edge.setTextSize(text.getTextSize());
        edge.setAlpha(221 * style.opacity / 255);
        layoutRows();
    }

    @Override protected void onSizeChanged(int w, int h, int oldW, int oldH) {
        super.onSizeChanged(w, h, oldW, oldH);
        if (style != null) layoutRows();
    }

    private void layoutRows() {
        Paint.FontMetrics metrics = text.getFontMetrics();
        step = Math.max(metrics.descent - metrics.ascent + edge.getStrokeWidth(),
                text.getTextSize() * style.linePercent / 100f);
        Row[] previous=lanes, tails=following;
        lanes = new Row[style.slots(getHeight(), step)];
        following=new Row[lanes.length];
        baseline = style.offset(getHeight(), step, lanes.length) +
                (step - metrics.ascent - metrics.descent) * .5f;
        active = 0;
        // Keep the current rolling rows at their elapsed time when a menu
        // changes appearance. A new speed starts with the next admission.
        // Preserve gaps between active rows when only opacity or speed changes.
        // Pin bottom comments relative to the bottom of the new range.
        for(int i=0;i<previous.length;i++) {
            Row row=previous[i];
            if(row==null || !style.visible(row.mode) || active>=style.maxRows) continue;
            int index=row.mode==4?lanes.length-previous.length+i:i;
            if(index<0 || index>=lanes.length || lanes[index]!=null) continue;
            row.width=text.measureText(row.body);
            lanes[index]=row;
            previous[i]=null;
            if(tails[i]!=null && style.visible(tails[i].mode)) {
                tails[i].width=text.measureText(tails[i].body);
                if(canFollow(row,tails[i],getWidth(),tv.px(18))) {
                    following[index]=tails[i];
                    tails[i]=null;
                }
            }
            active++;
        }
        for (Row r : previous) if (r != null) admit(r, false);
        for (Row r : tails) if (r != null) admit(r, false);
        invalidate();
    }

    private void admit(Row row, boolean fresh) {
        if(!style.visible(row.mode)) return;
        if(fresh) row.travel=row.fixed()?STAY:style.travel;
        if(active<Math.min(style.maxRows,lanes.length)) for (int j = 0; j < lanes.length; j++) {
            int index = row.mode == 4 ? lanes.length - 1 - j : j;
            if (lanes[index] != null) continue;
            row.width = text.measureText(row.body);
            lanes[index] = row;
            active++;
            return;
        }
        // Keep the light profile at one draw pair per occupied lane. In normal
        // mode reuse free horizontal space only if a faster row cannot catch up.
        if(light || row.fixed()) return;
        boolean measured=false;
        for(int i=0;i<lanes.length;i++) {
            Row lead=lanes[i];
            if(lead==null || following[i]!=null || lead.fixed() || row.start<=lead.start) continue;
            if(!measured) { row.width=text.measureText(row.body); measured=true; }
            if(canFollow(lead,row,getWidth(),tv.px(18))) {
                following[i]=row;
                return;
            }
        }
    }

    static boolean canFollow(Row lead,Row tail,int screen,float gap) {
        if(screen<=0 || lead.fixed() || tail.fixed() || lead.travel<=0 || tail.travel<=0) return false;
        long delta=(long)tail.start-lead.start;
        if(delta<=0) return false;
        // Relative separation is linear: check at entry and at the lead's exit.
        double leftAtEntry=delta*(screen+lead.width)/lead.travel-lead.width;
        double leftAtExit=screen-(lead.travel-delta)*(screen+tail.width)/tail.travel;
        return leftAtEntry>=gap && leftAtExit>=gap;
    }

    static List<Row> load(Transport net, long cid, boolean light) throws IOException {
        List<Row> rows = net.getPublic("https://comment.bilibili.com/" + cid + ".xml",
                "https://api.bilibili.com/x/v1/dm/list.so?oid=" + cid,
                4 * 1024 * 1024, true, raw -> {
                    try (InputStream xml = CommentStream.open(raw, light ? 6 * 1024 * 1024 : 10 * 1024 * 1024)) {
                        return parse(net, xml, light);
                    } catch (XmlPullParserException badXml) {
                        throw new Transport.Failure("弹幕数据格式异常");
                    }
                });
        return rows == null ? Collections.<Row>emptyList() : rows;
    }

    private static List<Row> parse(Transport net, InputStream input, boolean light)
            throws IOException, XmlPullParserException {
        XmlPullParser xml = Xml.newPullParser();
        xml.setFeature(XmlPullParser.FEATURE_PROCESS_DOCDECL, false);
        xml.setInput(input, "UTF-8");
        int bound = light ? 2400 : 5400, stride = 1, seen = 0;
        ArrayList<Row> result = new ArrayList<>();
        while (!net.closed() && xml.next() != XmlPullParser.END_DOCUMENT) {
            if (xml.getEventType() != XmlPullParser.START_TAG || !"d".equals(xml.getName())) continue;
            String spec = xml.getAttributeValue(null, "p");
            if (spec == null || spec.length() > 512 || seen++ % stride != 0) continue;
            String[] fields = spec.split(",", 5);
            if (fields.length < 4) continue;
            String body = xml.nextText().trim().replace('\n', ' ');
            if (body.isEmpty() || body.length() > 80) continue;
            try {
                double seconds = Double.parseDouble(fields[0]);
                if (!(seconds >= 0)) continue;
                long when = Math.round(seconds * 1000);
                int mode = Integer.parseInt(fields[1]);
                if (when < 0 || when > Integer.MAX_VALUE || mode < 1 || mode > 5) continue;
                result.add(new Row((int) when, Integer.parseInt(fields[3]) | 0xff000000, mode, body));
            } catch (NumberFormatException ignored) { continue; }
            if (result.size() >= bound) {
                for (int i = 0; i < bound / 2; i++) result.set(i, result.get(i * 2));
                result.subList(bound / 2, bound).clear();
                stride *= 2;
            }
        }
        Collections.sort(result, (a, b) -> a.start - b.start);
        return result;
    }

    List<Row> rows() { return all; }

    boolean hasRows() { return !all.isEmpty(); }

    void show(List<Row> items, int time) {
        all = items;
        seek(time);
    }

    void liveTick() {
        if(running && active>0 && !frameScheduled) invalidate();
    }

    void liveRow(Row row) {
        long now=SystemClock.uptimeMillis();
        if(!running) {
            liveStart=now;
            running=true;
        }
        all=Collections.singletonList(row);
        next=1;
        admit(new Row((int)(now-liveStart),row.color,row.mode,row.body),true);
        invalidate();
    }

    void seek(int time) {
        cancelFrame();
        java.util.Arrays.fill(lanes, null);
        java.util.Arrays.fill(following,null);
        active = 0;
        int low = 0, high = all.size();
        while (low < high) {
            int center = (low + high) >>> 1;
            if (all.get(center).start < time - 150) low = center + 1;
            else high = center;
        }
        next = low;
        liveStart=-1;
        clock.seek(time,SystemClock.uptimeMillis());
        invalidate();
    }

    void sync(int position, boolean play) {
        long now = SystemClock.uptimeMillis();
        if(clock.sync(position,play,now)) seek(position);
        boolean changed = running != play;
        running = play;
        if (!play) cancelFrame();
        if (!frameScheduled && (play || changed) &&
                (active > 0 || (next < all.size() && all.get(next).start <= position))) invalidate();
    }

    private void cancelFrame() {
        if (frameScheduled) removeCallbacks(frame);
        frameScheduled = false;
    }

    @Override protected void onDetachedFromWindow() {
        cancelFrame();
        running = false;
        super.onDetachedFromWindow();
    }

    private void drawRow(Canvas canvas,Row r,int time,float y) {
        float x=r.fixed()?(getWidth()-r.width)/2:
                getWidth()-(time-r.start)/(float)r.travel*(getWidth()+r.width);
        text.setColor(r.color);
        text.setAlpha(style.opacity);
        canvas.drawText(r.body,x,y,edge);
        canvas.drawText(r.body,x,y,text);
    }

    @Override protected void onDraw(Canvas canvas) {
        if (all.isEmpty()) return;
        long now=SystemClock.uptimeMillis();
        int time=liveStart>=0?(int)(now-liveStart):clock.frame(now);
        boolean moving = false;
        for (int i = 0; i < lanes.length; i++) {
            Row r = lanes[i];
            if (r != null && time - r.start >= r.travel) {
                lanes[i]=following[i];
                following[i]=null;
                if(lanes[i]==null || time-lanes[i].start>=lanes[i].travel) {
                    lanes[i]=null;
                    active--;
                }
            }
        }
        while (next < all.size() && all.get(next).start <= time) {
            Row r = all.get(next++);
            if (r.start >= time - 500) admit(r, true);
        }
        for (int i = 0; i < lanes.length; i++) {
            Row r = lanes[i];
            if (r == null) continue;
            if (!r.fixed()) moving = true;
            float y=baseline+i*step;
            drawRow(canvas,r,time,y);
            if(following[i]!=null) drawRow(canvas,following[i],time,y);
        }
        // Repaints of an overlaid TV menu must not enqueue a second animation.
        // Fixed comments expire on the player's existing progress tick.
        if (moving && running && !frameScheduled && (liveStart>=0 || clock.advancing(now)))
            frameScheduled = postDelayed(frame,Math.max(1L,(light?40:30)-(SystemClock.uptimeMillis()-now)));
    }
}
