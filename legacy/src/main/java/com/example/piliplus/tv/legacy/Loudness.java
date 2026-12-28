package com.example.piliplus.tv.legacy;

import java.io.*;
import org.json.JSONObject;

/** Per-track gain for both decoders, optional linked stereo compressor for PCM. */
final class Loudness {
    static final String[] MODES={"关闭","片源响度均衡","动态均衡 · 兼容软解"};
    static final int[] TARGETS={-16,-18,-20,-23,-26};
    static final int[] LIMITS={0,3,6,9};
    static final String NAME="loudness.bin";
    final double integrated,peak;

    Loudness(double integrated,double peak) { this.integrated=integrated; this.peak=peak; }

    static Loudness parse(JSONObject data) {
        if(data==null) return null;
        double i=data.optDouble("measured_i",Double.NaN),tp=data.optDouble("measured_tp",Double.NaN);
        if(!(i>=-70 && i<0)) return null;
        return new Loudness(i,tp>=-90 && tp<=12?tp:0);
    }

    static float gain(Loudness level,int target,int maxBoost) {
        if(level==null) return 1;
        double db=Math.min(target-level.integrated,Math.min(maxBoost,-1-level.peak));
        return (float)Math.pow(10,Math.max(-30,db)/20);
    }

    static synchronized Loudness read(File dir) {
        File current=new File(dir,NAME);
        if(!current.exists()) current=new File(dir,NAME+".bak");
        try(DataInputStream input=new DataInputStream(new FileInputStream(current))) {
            double i=input.readDouble(),tp=input.readDouble();
            return i>=-70 && i<0 && tp>=-90 && tp<=12 && input.read()==-1?new Loudness(i,tp):null;
        } catch(IOException bad) { return null; }
    }

    static synchronized void save(File dir,Loudness level) throws IOException {
        if(level==null) throw new Transport.Failure("未提供音量均衡数据，已保留原有数据");
        File temp=new File(dir,NAME+".tmp");
        try {
            try(DataOutputStream out=new DataOutputStream(new FileOutputStream(temp))) {
                out.writeDouble(level.integrated); out.writeDouble(level.peak);
            }
            File current=new File(dir,NAME),backup=new File(dir,NAME+".bak");
            if(!temp.renameTo(current)) {
                if(!current.isFile() || (backup.exists() && !backup.delete()) || !current.renameTo(backup)) throw new IOException();
                if(!temp.renameTo(current)) {
                    backup.renameTo(current);
                    throw new IOException();
                }
            }
            if(backup.exists()) backup.delete();
        } finally { if(temp.exists()) temp.delete(); }
    }

    static final class Filter {
        private final boolean dynamic;
        private final float desired,ceiling;
        private float current=1;
        Filter(boolean dynamic,float desired,float ceiling) {
            this.dynamic=dynamic; this.desired=desired; this.ceiling=ceiling;
        }

        void process(byte[] pcm,int bytes) {
            // Signed little-endian 44.1 kHz stereo. One shared envelope keeps the image centered.
            int end=bytes&~3;
            for(int start=0;start<end;start+=1764) {
                int stop=Math.min(end,start+1764);
                int peak=0;
                long sum=0;
                for(int i=start;i<stop;i+=2) {
                    int sample=(pcm[i]&255)|(pcm[i+1]<<8);
                    peak=Math.max(peak,Math.abs(sample));
                    sum+=(long)sample*sample;
                }
                float next=desired;
                if(dynamic) {
                    double rms=Math.sqrt(2.0*sum/(stop-start));
                    next=rms<100?1:Math.min(ceiling,(float)(desired/rms));
                }
                float cap=peak==0?ceiling:Math.min(ceiling,29204f/peak);
                next=Math.min(cap,next);
                int frames=(stop-start)/4;
                float step=1f/(next<current?440:22050);
                float blend=frames*step/(1+frames*step);
                float target=Math.min(cap,current+blend*(next-current));
                current=Math.min(current,cap);
                float increment=(target-current)/frames;
                for(int i=start;i<stop;i+=4) {
                    current+=increment;
                    for(int j=i;j<i+4;j+=2) {
                        int sample=Math.round(((pcm[j]&255)|(pcm[j+1]<<8))*current);
                        pcm[j]=(byte)sample;
                        pcm[j+1]=(byte)(sample>>8);
                    }
                }
                current=target;
            }
        }
    }
}
