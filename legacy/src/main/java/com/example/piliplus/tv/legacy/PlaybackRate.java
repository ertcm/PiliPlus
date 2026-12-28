package com.example.piliplus.tv.legacy;

final class PlaybackRate {
    static final int[] PRESETS={50,75,100,125,150,175,200};
    static int valid(int rate) { return rate>=50 && rate<=200?rate:100; }
    static int adjust(int rate,int step) { return Math.max(50,Math.min(200,rate+step)); }
    static String label(int rate) {
        int fraction=rate%100;
        return rate/100+(fraction==0?"":fraction%10==0?"."+fraction/10:"."+(fraction<10?"0":"")+fraction)+" ×";
    }
    static long elapsed(long real,int rate) { return real*rate/100; }
    static long wall(int pts,int rate) { return pts*100L/rate; }

    @android.annotation.TargetApi(23)
    static final class Modern {
        private static android.media.PlaybackParams params(int value) {
            return new android.media.PlaybackParams().allowDefaults().setPitch(1f).setSpeed(value/100f)
                    .setAudioFallbackMode(android.media.PlaybackParams.AUDIO_FALLBACK_MODE_FAIL);
        }
        static void set(android.media.MediaPlayer player,int value) {
            player.setPlaybackParams(params(value));
        }
        static void set(android.media.AudioTrack track,int value) {
            track.setPlaybackParams(params(value));
        }
    }
}
