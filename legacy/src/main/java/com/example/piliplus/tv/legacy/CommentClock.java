package com.example.piliplus.tv.legacy;

/** Interpolate between player ticks, but never run indefinitely on a stalled decoder. */
final class CommentClock {
    // The playing HUD samples the decoder every 200 ms. Leave room for a late sample.
    static final int MAX_LEAD=350;
    private int sample,floor,rate=100;
    private long sampledAt;
    private boolean playing;

    void seek(int position,long now) {
        sample=floor=position;
        sampledAt=now;
    }

    void rate(int value,int position,long now) {
        sync(position,playing,now);
        rate=PlaybackRate.valid(value);
    }

    boolean sync(int position,boolean play,long now) {
        long delta=position-(long)sample;
        long expected=playing?PlaybackRate.elapsed(Math.max(0,now-sampledAt),rate):0;
        // Real seeks arrive separately. Treat a large unannounced player jump
        // as a seek too, without clearing lanes just because a tick came late.
        boolean jump=delta < -1000 || delta > expected+1000;
        if(jump) seek(position,now);
        else if(position!=sample || play!=playing) {
            floor=Math.max(floor,position);
            sample=position;
            sampledAt=now;
        }
        playing=play;
        return jump;
    }

    boolean advancing(long now) { return playing && now-sampledAt<MAX_LEAD; }

    int frame(long now) {
        long elapsed=playing?Math.max(0,Math.min(MAX_LEAD,now-sampledAt)):0;
        long estimate=sample+PlaybackRate.elapsed(elapsed,rate);
        // A coarse or repeated sample must not make text slide backwards.
        floor=(int)Math.min(Integer.MAX_VALUE,Math.max(floor,estimate));
        return floor;
    }
}
