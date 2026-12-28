package com.example.piliplus.tv.legacy;

import java.io.*;
import org.json.JSONObject;
import org.junit.Test;
import org.junit.Rule;
import org.junit.rules.TemporaryFolder;
import static org.junit.Assert.*;

public class LoudnessTest {
    @Rule public TemporaryFolder files=new TemporaryFolder();

    @Test public void missingAndBounded() throws Exception {
        assertNull(Loudness.parse(new JSONObject().put("measured_i",0)));
        assertEquals(1,Loudness.gain(null,-18,0),0);
        assertEquals(1,Loudness.gain(new Loudness(-30,-12),-18,0),0);
        assertEquals(0.501,Loudness.gain(new Loudness(-12,-2),-18,0),0.001);
        assertEquals(1.995,Loudness.gain(new Loudness(-30,-12),-18,6),0.001);
        assertEquals(1,Loudness.gain(new Loudness(-30,-1),-18,6),0);
    }

    @Test public void cache() throws Exception {
        File dir=files.newFolder();
        assertNull(Loudness.read(dir));
        Loudness.save(dir,new Loudness(-20,-3));
        assertThrows(IOException.class,()->Loudness.save(dir,null));
        assertEquals(-20,Loudness.read(dir).integrated,0);
        Loudness.save(dir,new Loudness(-23,-6));
        assertEquals(-6,Loudness.read(dir).peak,0);
        assertTrue(new File(dir,Loudness.NAME).renameTo(new File(dir,Loudness.NAME+".bak")));
        assertEquals(-6,Loudness.read(dir).peak,0);
    }

    @Test public void linkedStereo() {
        Loudness.Filter f=new Loudness.Filter(true,4000,2);
        byte[] audio=new byte[1764];
        for(int n=0;n<300;n++) {
            for(int i=0;i<audio.length;i+=4) {
                audio[i]=0; audio[i+1]=4; audio[i+2]=0; audio[i+3]=-4;
            }
            f.process(audio,audio.length);
        }
        int left=(audio[0]&255)+(audio[1]<<8),right=(audio[2]&255)+(audio[3]<<8);
        assertTrue(left>1900 && left<=2048);
        assertEquals(left,-right,1);
        audio[0]=0; audio[1]=-128;
        f.process(audio,audio.length);
        int sample=(audio[0]&255)+(audio[1]<<8);
        assertTrue(sample>=-29205 && sample<0);
    }
}
