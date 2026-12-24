// Pengganti beban IDE/Gradle: menahan heap tersentuh (resident) dan menjalankan N thread sibuk.
// Pakai: java Hog.java <heapMB> <threadSibuk> <detik>
public class Hog {
    public static void main(String[] a) throws Exception {
        int heapMb = Integer.parseInt(a[0]), threads = Integer.parseInt(a[1]), secs = Integer.parseInt(a[2]);
        byte[][] blocks = new byte[heapMb][]; // 1 MB per blok
        for (int i = 0; i < heapMb; i++) { blocks[i] = new byte[1 << 20]; java.util.Arrays.fill(blocks[i], (byte) (i + 1)); }
        long end = System.currentTimeMillis() + secs * 1000L;
        for (int t = 0; t < threads; t++) new Thread(() -> { double x = 1; while (System.currentTimeMillis() < end) x = Math.sin(x) * Math.cos(x) + 1.0001; }).start();
        long sum = 0; java.util.Random r = new java.util.Random();
        while (System.currentTimeMillis() < end) { for (int k = 0; k < 2000; k++) sum += blocks[r.nextInt(heapMb)][r.nextInt(1 << 20)]; Thread.sleep(5); }
        System.out.println("selesai " + sum);
    }
}
