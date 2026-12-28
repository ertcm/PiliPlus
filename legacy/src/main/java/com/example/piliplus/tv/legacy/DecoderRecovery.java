package com.example.piliplus.tv.legacy;

/** Only a confirmed retry overrides the forced system decoder for this episode. */
final class DecoderRecovery {
    boolean offered,temporary;

    int mode(int preference,int sdk) {
        return temporary ? SoftwarePlayer.compatibleMode(sdk) : preference;
    }

    void error(int mode,int extra,boolean networkFailure) {
        if(!temporary && mode==1 && extra==-12 && !networkFailure) offered=true;
    }

    void start() { offered=false; }

    boolean accept() {
        if(!offered) return false;
        offered=false;
        temporary=true;
        return true;
    }

    void reset() { temporary=false; offered=false; }
}
