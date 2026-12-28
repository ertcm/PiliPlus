package com.example.piliplus.tv.legacy;

import org.junit.Test;
import static org.junit.Assert.*;

public class AppearanceTest {
    private static double channel(int color) {
        double value = (color & 255)/255.0;
        return value <= .04045 ? value/12.92 : Math.pow((value+.055)/1.055,2.4);
    }
    private static double luminance(int c) {
        return .2126*channel(c>>16)+.7152*channel(c>>8)+.0722*channel(c);
    }
    private static void readable(int fg,int bg) {
        double a = luminance(fg)+.05, b = luminance(bg)+.05;
        assertTrue(Integer.toHexString(fg)+" / "+Integer.toHexString(bg),Math.max(a/b,b/a)>=4.5);
    }
    @Test public void contrastForPresetsAndExtremes() {
        assertEquals(Appearance.NAMES.length,Appearance.SEEDS.length);
        int[] seeds=java.util.Arrays.copyOf(Appearance.SEEDS,Appearance.SEEDS.length+2);
        seeds[seeds.length-1]=0xffffffff;
        for (int seed:seeds) for (int mode=0;mode<4;mode++) {
            Appearance a=new Appearance(mode,false,seed,1);
            readable(a.onAccent,a.accent);
            readable(a.accent,a.bg);
            readable(a.text,a.selector);
            readable(a.muted,a.panel);
        }
    }
    @Test public void systemFollowsNightAndBlackRemainsBlack() {
        assertEquals(0xff000000,new Appearance(2,false,0,0).bg);
        assertEquals(new Appearance(0,false,0,0).bg,new Appearance(3,true,0,0).bg);
        assertEquals(new Appearance(1,false,0,0).bg,new Appearance(3,false,0,0).bg);
    }
}
