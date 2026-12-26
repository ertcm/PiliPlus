package com.example.piliplus.tv.legacy;

import org.junit.Test;

import static org.junit.Assert.*;

import java.io.IOException;
import java.util.Arrays;
import java.util.Random;

public final class ReadWindowTest {
    @Test public void memoryBudgetAccountsForHeapAndPlatformDemuxer() {
        long mib = 1024L * 1024;
        assertEquals(192, MediaReader.budgetKb(14, 16 * mib));
        assertEquals(192, MediaReader.budgetKb(23, 24 * mib));
        assertEquals(384, MediaReader.budgetKb(23, 32 * mib));
        assertEquals(384, MediaReader.budgetKb(22, 64 * mib));
        assertEquals(1024, MediaReader.budgetKb(23, 48 * mib));
    }

    private static final class Content implements ReadWindow.Source {
        final byte[] data = new byte[4 * 1024 * 1024];
        int requests;
        int chunk = 32768;
        long cursor = -1;

        Content() { new Random(8).nextBytes(data); }

        public int read(long position, byte[] target, int offset, int size) {
            if (position >= data.length) return -1;
            if (cursor != position) requests++;
            int n = Math.min(chunk, Math.min(size, data.length - (int) position));
            System.arraycopy(data, (int) position, target, offset, n);
            cursor = position + n;
            return n;
        }
    }

    @Test public void scatteredSampleTablesDoNotReconnectForEveryFrame() throws Exception {
        Content sample = new Content();
        ReadWindow window = new ReadWindow(1024 * 1024, sample);
        byte[] out = new byte[2048];
        int[] tables = {586463, 762867, 1401159, 1676751, 1936503};
        for (int frame = 0; frame < 192; frame++) {
            for (int table : tables) {
                int at = table + frame * 4;
                assertEquals(4, window.read(at, out, 0, 4));
                assertEquals(sample.data[at], out[0]);
            }
            assertEquals(2048, window.read(2700000 + frame * 2048, out, 0, 2048));
        }
        assertTrue("range requests: " + sample.requests, sample.requests <= 7);
    }

    @Test public void rereadingHeaderPreservesStreamAcrossPageEviction() throws Exception {
        Content sample = new Content();
        sample.chunk = 35;
        ReadWindow window = new ReadWindow(1024, sample);
        byte[] data = new byte[5000];
        assertEquals(5000, window.read(0, data, 0, data.length));
        assertArrayEquals(Arrays.copyOf(sample.data, 5000), data);
        assertEquals(20, window.read(0, data, 0, 20));
        assertEquals(200, window.read(5000, data, 0, 200));
        assertArrayEquals(Arrays.copyOfRange(sample.data, 5000, 5200), Arrays.copyOf(data, 200));
        assertEquals(1, sample.requests);
    }

    @Test public void shortReadsSeeksAndEndOfSourceMatchTheOriginalBytes() throws Exception {
        Content sample = new Content();
        Random random = new Random(22);
        ReadWindow window = new ReadWindow(8192, sample);
        byte[] out = new byte[2100];
        int cursor = 0;
        for (int i = 0; i < 8000; i++) {
            sample.chunk = 1 + random.nextInt(1900);
            if (i % 33 == 0) cursor = random.nextInt(sample.data.length + 200);
            cursor = Math.max(0, cursor + random.nextInt(1850) - 995);
            int length = random.nextInt(2048);
            int n = window.read(cursor, out, 9, length);
            int expected = length == 0 ? 0 : cursor >= sample.data.length ? -1 :
                    Math.min(length, sample.data.length - cursor);
            assertEquals(expected, n);
            if (n > 0) {
                assertArrayEquals(Arrays.copyOfRange(sample.data, cursor, cursor + n),
                        Arrays.copyOfRange(out, 9, 9 + n));
                cursor += n;
            }
        }
        assertEquals(9, window.read(sample.data.length - 9, out, 0, 22));
        assertEquals(-1, window.read(sample.data.length, out, 0, 1));
        assertEquals(0, window.read(sample.data.length, out, 0, 0));
    }

    @Test(timeout = 3000) public void rejectsInvalidReadsAndNonProgressingSources() throws Exception {
        byte[] buf = new byte[10];
        ReadWindow zero = new ReadWindow(512, (at, data, offset, count) -> 0);
        assertThrows(IOException.class, () -> zero.read(0, buf, 0, 1));
        assertThrows(IOException.class, () -> zero.read(-1, buf, 0, 0));
        assertThrows(IOException.class, () -> zero.read(0, buf, 10, 1));
        assertThrows(IOException.class, () -> zero.read(Long.MAX_VALUE, buf, 0, 1));
        ReadWindow wide = new ReadWindow(8, (at, data, offset, count) -> count + 1);
        assertThrows(IOException.class, () -> wide.read(0, buf, 0, 1));
        ReadWindow huge = new ReadWindow(1024, (at, data, offset, count) -> {
            data[offset] = (byte) at;
            return 1;
        });
        assertEquals(3, huge.read(0x1_0000_0000L + 17, buf, 0, 3));
        assertEquals(19, buf[2]);
    }
}
