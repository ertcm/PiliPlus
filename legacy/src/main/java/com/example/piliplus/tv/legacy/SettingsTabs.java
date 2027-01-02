package com.example.piliplus.tv.legacy;

/** Row ids are shared by the menu actions and their focus restoration callbacks. */
final class SettingsTabs {
    static final String[] TITLES={"通用","播放","弹幕与直播","账号","网络与存储","关于"};
    static final int[][] ROWS={
            {0,13,14,2,15},
            {1,5,12,8,9,24},
            {3,4,25,26,27},
            {19,21,22,20,23,6},
            {18,16,17},
            {10,11,28,7}
    };
    final int[] remembered=new int[ROWS.length];
    int tab;
    int row=-1;

    void restore(int id) {
        row=-1;
        if(id<0) return;
        for(int t=0;t<ROWS.length;t++) for(int r=0;r<ROWS[t].length;r++)
            if(ROWS[t][r]==id) { tab=t; select(r); return; }
    }

    void select(int index) {
        row=Math.max(-1,Math.min(index,ROWS[tab].length-1));
        if(row>=0) remembered[tab]=row;
    }

    void move(int direction) {
        tab=Math.max(0,Math.min(tab+direction,ROWS.length-1));
        row=-1;
    }

    int active() { return row<0?-1:ROWS[tab][row]; }
}
