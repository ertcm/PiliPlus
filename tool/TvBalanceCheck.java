import com.example.piliplus.TvAudioBalance;
import java.nio.ByteBuffer;
import java.nio.ByteOrder;

class TvBalanceCheck {
    private static int process(TvAudioBalance balance, int sample) {
        ByteBuffer src = ByteBuffer.allocate(48000 * 4).order(ByteOrder.nativeOrder());
        ByteBuffer dst = ByteBuffer.allocate(src.capacity()).order(ByteOrder.nativeOrder());
        while (src.hasRemaining()) src.putShort((short)sample).putShort((short)(-sample/2));
        balance.process(src.flip(), dst, 2, 48000);
        if (src.hasRemaining() || dst.hasRemaining()) throw new AssertionError();
        int last = 0;
        dst.flip();
        while (dst.hasRemaining()) {
            last = dst.getShort();
            int other = dst.getShort();
            if (Math.abs(last+other*2)>1 || last*sample < 0) throw new AssertionError();
        }
        return last;
    }
    public static void main(String[] args) {
        var balance = new TvAudioBalance();
        var empty = ByteBuffer.allocateDirect(0);
        balance.process(empty, empty, 2, 48000);
        if (process(balance,-32768)!=-32768) throw new AssertionError();
        int quiet=4000, loud=32000;
        for (int level=1;level<=3;level++) {
            balance.setLevel(level);
            balance.reset();
            int a=process(balance,4000);
            int b=process(balance,32000);
            if (a<=quiet || b>=loud || process(balance,0)!=0) throw new AssertionError();
            quiet=a;
            loud=b;
        }
        balance.setLevel(0);
        if(process(balance,4000)!=4000) throw new AssertionError();
        System.out.println("PCM balance checks passed");
    }
}
