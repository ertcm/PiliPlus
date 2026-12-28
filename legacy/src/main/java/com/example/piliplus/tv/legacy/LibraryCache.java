package com.example.piliplus.tv.legacy;

import java.io.File;
import java.io.IOException;
import java.util.Locale;

final class LibraryCache {
    static final String[] MODES = {"关闭","仅栏目列表","列表和首屏封面"};
    static final String[] CAPACITIES={"自动（最多 45 个缓存文件）","256 KB","512 KB","1 MB","2 MB","4 MB"};
    static volatile int capacity;
    private static volatile int generation;

    static void afterWrite(File file) {
        if(file==null || capacity==0) return;
        try { trim(file.getParentFile(),capacity); }
        catch(IOException | SecurityException ignored) { /* Optional cache. */ }
    }

    static synchronized int trim(File root,int option) throws IOException {
        if(option==0) return 0;
        if(root==null || !root.isDirectory() || option<0 || option>=CAPACITIES.length) throw new IOException();
        File dir=root.getCanonicalFile();
        long limit=262144L<<(option-1);
        java.util.List<File> files=new java.util.ArrayList<>();
        long bytes=0;
        for(int type=0;type<=Shelf.PRECIOUS;type++) {
            for(int i=-1;i<8;i++) {
                File f=new File(dir,i<0?"public-"+type+".json":"public-cover-"+type+"-"+i);
                if(!f.isFile() || !f.equals(f.getCanonicalFile())) continue;
                bytes+=f.length();
                files.add(f);
            }
        }
        if(bytes<=limit) return 0;
        java.util.Collections.sort(files,(a,b)->{
            boolean cover=a.getName().startsWith("public-cover-");
            if(cover!=b.getName().startsWith("public-cover-")) return cover?-1:1;
            long x=a.lastModified(),y=b.lastModified();
            return x==y?a.getName().compareTo(b.getName()):x<y?-1:1;
        });
        int failed=0;
        for(File f:files) {
            if(bytes<=limit) break;
            long size=f.length();
            if(f.delete()) bytes-=size; else failed++;
        }
        return failed;
    }
    static int generation() { return generation; }

    static final class Usage {
        long feeds, covers;
        int failed;
        String label() {
            return String.format(Locale.US,"栏目列表 %.1f KB    封面 %.1f KB",feeds/1024.0,covers/1024.0)
                    + (failed == 0 ? "" : "    无法清理 " + failed + " 项");
        }
    }

    // Only the fixed slots used by public feeds. Never traverse directories or
    // touch resumable APK downloads, user records, drafts or unrelated files.
    static synchronized Usage inspect(File root, boolean clear) throws IOException {
        if (root == null || !root.isDirectory()) throw new IOException();
        if (clear) generation++;
        Usage result = new Usage();
        File dir = root.getCanonicalFile();
        for (int type=0; type<=Shelf.PRECIOUS; type++) {
            result.feeds += inspectSlot(dir,"public-"+type+".json",clear,result);
            for (int i=0; i<8; i++)
                result.covers += inspectSlot(dir,"public-cover-"+type+"-"+i,clear,result);
        }
        return result;
    }

    private static long inspectSlot(File root,String name,boolean clear,Usage result) throws IOException {
        File file = new File(root,name);
        if (!file.isFile() || !file.equals(file.getCanonicalFile())) return 0;
        if (clear) {
            if (file.delete()) return 0;
            result.failed++;
        }
        return file.length();
    }
}
