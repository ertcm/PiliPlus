package com.example.piliplus.tv.legacy;

final class Appearance {
    static final String[] MODES = {"深色","浅色","纯黑","跟随系统"};
    static final String[] FONTS = {"90%","100%","110%","120%"};
    static final String[] NAMES = {"默认绿","粉红色","红色","橙色","琥珀色","黄色","酸橙色","浅绿色","绿色",
            "青色","蓝绿色","浅蓝色","蓝色","靛蓝色","紫色","深紫色","蓝灰色","棕色","灰色"};
    static final int[] SEEDS = {0xff5cb67b,0xffff7299,0xfff44336,0xffff9800,0xffffc107,0xffffeb3b,
            0xffcddc39,0xff8bc34a,0xff4caf50,0xff009688,0xff00bcd4,0xff03a9f4,0xff2196f3,
            0xff3f51b5,0xff9c27b0,0xff673ab7,0xff607d8b,0xff795548,0xff9e9e9e};
    static final int BROWN = 17, CUSTOM = 19, SYSTEM = 20;
    final int bg, panel, surface, text, muted, accent, onAccent, selector;
    final float font;

    Appearance(int mode, boolean night, int seed, int scale) {
        boolean light = mode == 1 || (mode == 3 && !night);
        bg = light ? 0xfff7f6f5 : mode == 2 ? 0xff000000 : 0xff0c0e15;
        panel = light ? 0xffffffff : mode == 2 ? 0xff101010 : 0xff1b1c23;
        surface = light ? 0xffeae7e5 : mode == 2 ? 0xff202020 : 0xff272830;
        text = light ? 0xff24201e : 0xffffffff;
        muted = light ? 0xff56504c : 0xffaab1bf;
        accent = light ? mix(seed,0,56) : seed == SEEDS[BROWN] ? 0xffffad8e : mix(seed,0xffffff,52);
        onAccent = light ? 0xffffffff : 0xff160f0b;
        selector = mix(panel,accent,light ? 16 : 19);
        font = (90 + scale * 10)/100f;
    }

    static int mix(int base,int other,int percent) {
        int rgb = 0xff000000;
        for (int shift=0;shift<24;shift+=8) {
            int a = (base >>> shift)&255, b = (other >>> shift)&255;
            rgb |= ((a*(100-percent)+b*percent)/100)<<shift;
        }
        return rgb;
    }
}
