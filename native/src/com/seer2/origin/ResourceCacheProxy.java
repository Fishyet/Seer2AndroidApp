package com.seer2.origin;

import android.util.Base64;
import android.util.Log;

import java.io.BufferedInputStream;
import java.io.BufferedOutputStream;
import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.HttpURLConnection;
import java.net.InetAddress;
import java.net.ServerSocket;
import java.net.Socket;
import java.net.URI;
import java.net.URL;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.text.SimpleDateFormat;
import java.util.Date;
import java.util.Locale;
import java.util.Set;
import java.util.TimeZone;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.RejectedExecutionException;
import java.util.concurrent.atomic.AtomicLong;

final class ResourceCacheProxy {
    private static final String TAG = "Seer2CacheProxy";
    private static final String SEER2_PREFIX = "/seer2";
    private static final String BLOOM_PATH = "/config/bloom-path.data";
    private static final String RELEASE_PATH = "/config/android-release.json";
    private static final String OFFICIAL_BASE = "http://seer2.61.com/";
    private static final String CROSSDOMAIN_XML =
        "<?xml version=\"1.0\"?><!DOCTYPE cross-domain-policy SYSTEM " +
            "\"http://www.macromedia.com/xml/dtds/cross-domain-policy.dtd\">" +
            "<cross-domain-policy><allow-access-from domain=\"*\" /></cross-domain-policy>";
    private static final long REVALIDATE_COOLDOWN_MS = 5L * 60L * 1000L;
    private static final int CONNECT_TIMEOUT_MS = 8000;
    private static final int READ_TIMEOUT_MS = 20000;

    private final File cacheDir;
    private final Set<String> inFlightChecks = ConcurrentHashMap.newKeySet();
    private final Set<Socket> clients = ConcurrentHashMap.newKeySet();
    private final Set<HttpURLConnection> upstreamConnections = ConcurrentHashMap.newKeySet();
    private final ConcurrentHashMap<String, Long> lastCheckedAt = new ConcurrentHashMap<>();
    private final AtomicLong hitCount = new AtomicLong();
    private final AtomicLong fetchCount = new AtomicLong();

    private ServerSocket serverSocket;
    private ExecutorService requestPool;
    private ExecutorService revalidatePool;
    private volatile boolean running;
    private volatile long cacheEpoch;
    private volatile String remoteBase;
    private volatile BloomFilter bloom;
    private int port;

    ResourceCacheProxy(File cacheDir) {
        this.cacheDir = cacheDir;
    }

    synchronized String start(String remoteBaseUrl) throws IOException {
        URI endpoint = URI.create(remoteBaseUrl);
        String scheme = endpoint.getScheme();
        if (endpoint.getHost() == null || !("http".equalsIgnoreCase(scheme) || "https".equalsIgnoreCase(scheme))
            || endpoint.getUserInfo() != null || endpoint.getRawQuery() != null || endpoint.getRawFragment() != null) {
            throw new IllegalArgumentException("Invalid resource server URL from DNS");
        }
        this.remoteBase = remoteBaseUrl.endsWith("/") ? remoteBaseUrl : remoteBaseUrl + "/";
        if (running && serverSocket != null && !serverSocket.isClosed()) {
            return "http://127.0.0.1:" + port + SEER2_PREFIX + "/";
        }
        if (!cacheDir.exists()) {
            cacheDir.mkdirs();
        }
        cleanLeftoverTemps();
        serverSocket = new ServerSocket(0, 64, InetAddress.getByName("127.0.0.1"));
        port = serverSocket.getLocalPort();
        requestPool = Executors.newFixedThreadPool(24);
        revalidatePool = Executors.newFixedThreadPool(4);
        running = true;

        ServerSocket listener = serverSocket;
        Thread acceptThread = new Thread(() -> acceptLoop(listener), "Seer2CacheProxy-Accept");
        acceptThread.setDaemon(true);
        acceptThread.start();
        Log.i(TAG, "Proxy started on 127.0.0.1:" + port + " remote=" + remoteBase);
        return "http://127.0.0.1:" + port + SEER2_PREFIX + "/";
    }

    synchronized void stop() {
        if (!running) return;
        running = false;
        cacheEpoch++;
        if (serverSocket != null) {
            try {
                serverSocket.close();
            } catch (IOException ignored) {
            }
            serverSocket = null;
        }
        if (requestPool != null) {
            requestPool.shutdownNow();
            requestPool = null;
        }
        if (revalidatePool != null) {
            revalidatePool.shutdownNow();
            revalidatePool = null;
        }
        for (Socket client : clients) {
            try {
                client.close();
            } catch (IOException ignored) {
            }
        }
        clients.clear();
        for (HttpURLConnection upstream : upstreamConnections) closeUpstream(upstream);
        inFlightChecks.clear();
        Log.i(TAG, "Proxy stopped; listener and tracked connections closed");
    }

    String statsJson() {
        long files = 0;
        long bytes = 0;
        File[] list = cacheDir.listFiles();
        if (list != null) {
            for (File f : list) {
                if (f.isFile() && !f.getName().endsWith(".tmp")) {
                    files++;
                    bytes += f.length();
                }
            }
        }
        return "{\"files\":" + files +
            ",\"bytes\":" + bytes +
            ",\"hits\":" + hitCount.get() +
            ",\"fetches\":" + fetchCount.get() + "}";
    }

    synchronized int clearCache() throws IOException {
        cacheEpoch++;
        int deleted = 0;
        File[] list = cacheDir.listFiles();
        if (list == null && cacheDir.exists()) throw new IOException("Cannot read cache directory");
        if (list != null) {
            for (File f : list) {
                if (!f.isFile()) continue;
                if (f.delete()) deleted++;
                else if (f.exists()) throw new IOException("Cannot delete cache file " + f.getName());
            }
        }
        lastCheckedAt.clear();
        hitCount.set(0);
        fetchCount.set(0);
        Log.i(TAG, "Cleared cache files: " + deleted);
        return deleted;
    }

    private void cleanLeftoverTemps() {
        File[] list = cacheDir.listFiles();
        if (list == null) return;
        for (File f : list) {
            if (f.isFile() && f.getName().endsWith(".tmp")) {
                f.delete();
            }
        }
    }

    private void acceptLoop(ServerSocket listener) {
        while (!listener.isClosed()) {
            try {
                Socket client = listener.accept();
                client.setTcpNoDelay(true);
                client.setSoTimeout(30000);
                dispatchClient(listener, client);
            } catch (IOException e) {
                if (!listener.isClosed()) {
                    Log.w(TAG, "Accept error: " + e.getMessage());
                }
            }
        }
    }

    private synchronized void dispatchClient(ServerSocket listener, Socket client) throws IOException {
        if (!running || listener != serverSocket) {
            client.close();
            return;
        }
        clients.add(client);
        requestPool.execute(() -> handleClient(client));
    }

    private void handleClient(Socket socket) {
        try (Socket s = socket;
             InputStream rawIn = new BufferedInputStream(s.getInputStream(), 4096);
             OutputStream out = new BufferedOutputStream(s.getOutputStream(), 16384)) {
            String requestLine = readLine(rawIn);
            if (requestLine == null || requestLine.isEmpty()) return;
            String[] parts = requestLine.split(" ");
            if (parts.length < 2) {
                sendSimple(out, 400, "Bad Request", "text/plain", "bad request".getBytes(StandardCharsets.UTF_8), null);
                return;
            }
            String method = parts[0].toUpperCase(Locale.US);
            String target = parts[1];
            // Drain request headers
            while (true) {
                String line = readLine(rawIn);
                if (line == null || line.isEmpty()) break;
            }
            if (!"GET".equals(method) && !"HEAD".equals(method)) {
                sendSimple(out, 405, "Method Not Allowed", "text/plain", "method not allowed".getBytes(StandardCharsets.UTF_8), null);
                return;
            }
            boolean headOnly = "HEAD".equals(method);

            String pathAndQuery = target;
            if (pathAndQuery.startsWith("http://") || pathAndQuery.startsWith("https://")) {
                int slash = pathAndQuery.indexOf('/', pathAndQuery.indexOf("://") + 3);
                pathAndQuery = slash >= 0 ? pathAndQuery.substring(slash) : "/";
            }
            int qIdx = pathAndQuery.indexOf('?');
            String urlPath = qIdx >= 0 ? pathAndQuery.substring(0, qIdx) : pathAndQuery;
            String query = qIdx >= 0 ? pathAndQuery.substring(qIdx + 1) : "";

            if ("/_proxy/sync-bloom".equals(urlPath)) {
                handleSyncBloom(out, headOnly);
                return;
            }
            if ("/crossdomain.xml".equals(urlPath)) {
                sendSimple(out, 200, "OK", "application/xml",
                    headOnly ? new byte[0] : CROSSDOMAIN_XML.getBytes(StandardCharsets.UTF_8), null);
                return;
            }
            if (!urlPath.startsWith(SEER2_PREFIX + "/") || urlPath.endsWith("/") || urlPath.endsWith("\\")
                || urlPath.contains("..") || urlPath.contains("\\")) {
                sendSimple(out, 403, "Forbidden", "text/plain", "not a valid path".getBytes(StandardCharsets.UTF_8), null);
                return;
            }

            String bloomPath = urlPath.substring(SEER2_PREFIX.length());
            if (BLOOM_PATH.equals(bloomPath)) {
                // Match seer2-next-client server.ts: 403 tells Seer2CoreDLL that proxy handles routing.
                sendSimple(out, 403, "Forbidden", "text/plain", new byte[0], null);
                return;
            }
            if (RELEASE_PATH.equals(bloomPath)) {
                String upstream = remoteBase + bloomPath.substring(1) + (query.isEmpty() ? "" : "?" + query);
                proxyPassThrough(out, upstream, headOnly);
                return;
            }

            serveGameResource(out, urlPath, bloomPath, query, headOnly);
        } catch (IOException ignored) {
        } finally {
            clients.remove(socket);
        }
    }

    private void handleSyncBloom(OutputStream out, boolean headOnly) throws IOException {
        HttpURLConnection conn = null;
        try {
            conn = openUpstream(remoteBase + BLOOM_PATH.substring(1), "GET");
            conn.setRequestProperty("Cache-Control", "no-cache");
            int status = conn.getResponseCode();
            if (status != 200) {
                byte[] msg = ("{\"ok\":false,\"status\":" + status + "}").getBytes(StandardCharsets.UTF_8);
                sendSimple(out, 502, "Bad Gateway", "application/json", headOnly ? new byte[0] : msg, null);
                return;
            }
            byte[] raw = readAllBytes(conn.getInputStream());
            BloomFilter parsed = BloomFilter.parse(new String(raw, StandardCharsets.UTF_8));
            this.bloom = parsed;
            byte[] ok = ("{\"ok\":true,\"bits\":" + parsed.bitCount() + "}").getBytes(StandardCharsets.UTF_8);
            sendSimple(out, 200, "OK", "application/json", headOnly ? new byte[0] : ok, null);
            Log.i(TAG, "Bloom synced: bits=" + parsed.bitCount());
        } catch (Exception e) {
            Log.e(TAG, "Bloom sync failed", e);
            byte[] err = ("{\"ok\":false,\"error\":\"" + sanitizeJson(e.getMessage()) + "\"}").getBytes(StandardCharsets.UTF_8);
            sendSimple(out, 502, "Bad Gateway", "application/json", headOnly ? new byte[0] : err, null);
        } finally {
            closeUpstream(conn);
        }
    }

    private void serveGameResource(OutputStream out, String urlPath, String bloomPath, String query, boolean headOnly) throws IOException {
        long epoch = cacheEpoch;
        BloomFilter currentBloom = this.bloom;
        boolean pathHitBloom = currentBloom != null && currentBloom.contains(bloomPath);
        String cacheName = md5Hex(urlPath.substring(1)) + "_" + urlPath.length();
        File cacheFile = new File(cacheDir, cacheName);

        if (cacheFile.isFile() && cacheFile.length() > 0) {
            long mtime = cacheFile.lastModified();
            if (pathHitBloom) {
                if (currentBloom.contains(bloomPath + "?v=" + mtime)) {
                    hitCount.incrementAndGet();
                    serveFile(out, cacheFile, urlPath, headOnly);
                    return;
                }
            } else {
                hitCount.incrementAndGet();
                serveFile(out, cacheFile, urlPath, headOnly);
                scheduleRevalidate(bloomPath, cacheFile, mtime, epoch);
                return;
            }
        }

        String upstream = (pathHitBloom ? remoteBase : OFFICIAL_BASE)
            + bloomPath.substring(1)
            + (query.isEmpty() ? "" : "?" + query);
        fetchStreamAndCache(out, upstream, urlPath, cacheFile, headOnly, epoch);
    }

    private void serveFile(OutputStream out, File file, String urlPath, boolean headOnly) throws IOException {
        long len = file.length();
        long mtime = file.lastModified();
        StringBuilder hdr = new StringBuilder(256);
        hdr.append("HTTP/1.1 200 OK\r\n");
        hdr.append("Content-Type: ").append(contentTypeFor(urlPath)).append("\r\n");
        hdr.append("Content-Length: ").append(len).append("\r\n");
        if (mtime > 0) {
            hdr.append("Last-Modified: ").append(formatHttpDate(mtime)).append("\r\n");
        }
        hdr.append("Access-Control-Allow-Origin: *\r\n");
        hdr.append("X-Hit: file\r\n");
        hdr.append("Connection: close\r\n\r\n");
        out.write(hdr.toString().getBytes(StandardCharsets.US_ASCII));
        if (!headOnly) {
            try (InputStream in = new FileInputStream(file)) {
                byte[] buf = new byte[16384];
                int n;
                while ((n = in.read(buf)) != -1) {
                    out.write(buf, 0, n);
                }
            }
        }
        out.flush();
    }

    private void fetchStreamAndCache(OutputStream out, String upstreamUrl, String urlPath, File cacheFile, boolean headOnly, long epoch) throws IOException {
        fetchCount.incrementAndGet();
        HttpURLConnection conn = null;
        File tmpFile = null;
        try {
            conn = openUpstream(upstreamUrl, headOnly ? "HEAD" : "GET");
            int status = conn.getResponseCode();
            String reason = conn.getResponseMessage();
            if (reason == null || reason.isEmpty()) reason = status == 200 ? "OK" : "Error";
            long contentLen = conn.getContentLengthLong();
            long mtime = resolveModifiedTime(conn);
            String ctype = conn.getContentType();
            if (ctype == null || ctype.isEmpty()) ctype = contentTypeFor(urlPath);

            StringBuilder hdr = new StringBuilder(256);
            hdr.append("HTTP/1.1 ").append(status).append(' ').append(reason).append("\r\n");
            hdr.append("Content-Type: ").append(ctype).append("\r\n");
            if (contentLen >= 0) {
                hdr.append("Content-Length: ").append(contentLen).append("\r\n");
            }
            if (mtime > 0) {
                hdr.append("Last-Modified: ").append(formatHttpDate(mtime)).append("\r\n");
            }
            hdr.append("Access-Control-Allow-Origin: *\r\n");
            hdr.append("X-Hit: fetch\r\n");
            hdr.append("Connection: close\r\n\r\n");
            out.write(hdr.toString().getBytes(StandardCharsets.US_ASCII));

            if (headOnly) {
                out.flush();
                return;
            }

            InputStream in = status >= 400 ? conn.getErrorStream() : conn.getInputStream();
            if (in == null) {
                out.flush();
                return;
            }

            boolean shouldCache = (status == 200);
            FileOutputStream cacheOut = null;
            long written = 0;
            try {
                if (shouldCache) {
                    if (!cacheDir.exists()) cacheDir.mkdirs();
                    tmpFile = new File(cacheDir, cacheFile.getName() + "." + Thread.currentThread().getId() + "." + System.nanoTime() + ".tmp");
                    cacheOut = new FileOutputStream(tmpFile);
                }
                byte[] buf = new byte[16384];
                int n;
                while ((n = in.read(buf)) != -1) {
                    out.write(buf, 0, n);
                    if (cacheOut != null) {
                        cacheOut.write(buf, 0, n);
                    }
                    written += n;
                }
                out.flush();
                if (cacheOut != null) {
                    cacheOut.close();
                    cacheOut = null;
                    boolean complete = written > 0 && (contentLen < 0 || written == contentLen);
                    if (complete) {
                        if (mtime > 0) {
                            tmpFile.setLastModified(mtime);
                        }
                        if (commitTemp(tmpFile, cacheFile, epoch)) {
                            tmpFile = null;
                        }
                    }
                }
            } finally {
                if (cacheOut != null) {
                    try {
                        cacheOut.close();
                    } catch (IOException ignored) {
                    }
                }
                try {
                    in.close();
                } catch (IOException ignored) {
                }
            }
        } catch (IOException e) {
            throw e;
        } finally {
            if (tmpFile != null && tmpFile.exists()) {
                tmpFile.delete();
            }
            closeUpstream(conn);
        }
    }

    private void proxyPassThrough(OutputStream out, String upstreamUrl, boolean headOnly) throws IOException {
        HttpURLConnection conn = null;
        try {
            conn = openUpstream(upstreamUrl, headOnly ? "HEAD" : "GET");
            conn.setRequestProperty("Cache-Control", "no-cache");
            int status = conn.getResponseCode();
            String reason = conn.getResponseMessage();
            if (reason == null || reason.isEmpty()) reason = status == 200 ? "OK" : "Error";
            InputStream in = headOnly ? null : (status >= 400 ? conn.getErrorStream() : conn.getInputStream());
            byte[] body = in != null ? readAllBytes(in) : new byte[0];
            String ctype = conn.getContentType();
            if (ctype == null || ctype.isEmpty()) ctype = "application/json";
            sendSimple(out, status, reason, ctype, body, "pass");
        } finally {
            closeUpstream(conn);
        }
    }

    private void scheduleRevalidate(String bloomPath, File cacheFile, long mtime, long epoch) {
        long now = System.currentTimeMillis();
        Long prev = lastCheckedAt.get(bloomPath);
        if (prev != null && now - prev < REVALIDATE_COOLDOWN_MS) {
            return;
        }
        if (!inFlightChecks.add(bloomPath)) {
            return;
        }
        ExecutorService pool = revalidatePool;
        if (pool == null || pool.isShutdown()) {
            inFlightChecks.remove(bloomPath);
            return;
        }
        try {
            pool.execute(() -> {
                HttpURLConnection conn = null;
                File tmp = null;
                try {
                    if (epoch != cacheEpoch) return;
                    lastCheckedAt.put(bloomPath, System.currentTimeMillis());
                    conn = openUpstream(OFFICIAL_BASE + bloomPath.substring(1), "GET");
                    if (mtime > 0) {
                        conn.setRequestProperty("If-Modified-Since", formatHttpDate(mtime));
                    }
                    int status = conn.getResponseCode();
                    if (status != 200) return;
                    long newMtime = resolveModifiedTime(conn);
                    if (newMtime > 0 && newMtime == mtime) return;
                    long contentLen = conn.getContentLengthLong();
                    tmp = new File(cacheDir, cacheFile.getName() + ".rv." + System.nanoTime() + ".tmp");
                    long written = 0;
                    try (InputStream in = conn.getInputStream();
                         FileOutputStream fos = new FileOutputStream(tmp)) {
                        byte[] buf = new byte[16384];
                        int n;
                        while ((n = in.read(buf)) != -1) {
                            fos.write(buf, 0, n);
                            written += n;
                        }
                    }
                    if (written > 0 && (contentLen < 0 || written == contentLen)) {
                        if (newMtime > 0) tmp.setLastModified(newMtime);
                        if (commitTemp(tmp, cacheFile, epoch)) {
                            tmp = null;
                        }
                    }
                } catch (Exception ignored) {
                } finally {
                    if (tmp != null && tmp.exists()) tmp.delete();
                    closeUpstream(conn);
                    inFlightChecks.remove(bloomPath);
                }
            });
        } catch (RejectedExecutionException ignored) {
            inFlightChecks.remove(bloomPath);
        }
    }

    private synchronized boolean commitTemp(File tmp, File target, long epoch) {
        return running && epoch == cacheEpoch && tmp.renameTo(target);
    }

    private synchronized HttpURLConnection openUpstream(String url, String method) throws IOException {
        if (!running) throw new IOException("Resource proxy is stopped");
        HttpURLConnection conn = (HttpURLConnection) new URL(url).openConnection();
        conn.setRequestMethod(method);
        conn.setConnectTimeout(CONNECT_TIMEOUT_MS);
        conn.setReadTimeout(READ_TIMEOUT_MS);
        conn.setInstanceFollowRedirects(true);
        conn.setUseCaches(false);
        upstreamConnections.add(conn);
        return conn;
    }

    private void closeUpstream(HttpURLConnection conn) {
        if (conn != null && upstreamConnections.remove(conn)) conn.disconnect();
    }

    private static long resolveModifiedTime(HttpURLConnection conn) {
        long lm = conn.getLastModified();
        if (lm > 0) return lm;
        String etag = conn.getHeaderField("ETag");
        if (etag != null) {
            String stripped = etag.trim();
            if (stripped.startsWith("W/")) stripped = stripped.substring(2).trim();
            if (stripped.startsWith("\"") && stripped.endsWith("\"") && stripped.length() > 2) {
                stripped = stripped.substring(1, stripped.length() - 1);
            }
            int dash = stripped.indexOf('-');
            if (dash > 0) {
                try {
                    return Long.parseLong(stripped.substring(0, dash), 16) * 1000L;
                } catch (NumberFormatException ignored) {
                }
            }
        }
        return System.currentTimeMillis();
    }

    private static void sendSimple(OutputStream out, int status, String reason, String contentType, byte[] body, String hit) throws IOException {
        StringBuilder hdr = new StringBuilder(200);
        hdr.append("HTTP/1.1 ").append(status).append(' ').append(reason).append("\r\n");
        hdr.append("Content-Type: ").append(contentType).append("\r\n");
        hdr.append("Content-Length: ").append(body.length).append("\r\n");
        hdr.append("Access-Control-Allow-Origin: *\r\n");
        if (hit != null) hdr.append("X-Hit: ").append(hit).append("\r\n");
        hdr.append("Connection: close\r\n\r\n");
        out.write(hdr.toString().getBytes(StandardCharsets.US_ASCII));
        if (body.length > 0) out.write(body);
        out.flush();
    }

    private static String readLine(InputStream in) throws IOException {
        ByteArrayOutputStream buf = new ByteArrayOutputStream(128);
        int b;
        while ((b = in.read()) != -1) {
            if (b == '\n') break;
            if (b != '\r') buf.write(b);
            if (buf.size() > 8192) throw new IOException("Header line too long");
        }
        if (b == -1 && buf.size() == 0) return null;
        return buf.toString("ISO-8859-1");
    }

    private static byte[] readAllBytes(InputStream in) throws IOException {
        ByteArrayOutputStream baos = new ByteArrayOutputStream(4096);
        byte[] buf = new byte[8192];
        int n;
        try {
            while ((n = in.read(buf)) != -1) {
                baos.write(buf, 0, n);
            }
        } finally {
            try {
                in.close();
            } catch (IOException ignored) {
            }
        }
        return baos.toByteArray();
    }

    private static String md5Hex(String value) {
        try {
            byte[] digest = MessageDigest.getInstance("MD5").digest(value.getBytes(StandardCharsets.UTF_8));
            char[] hex = new char[32];
            final char[] digits = "0123456789abcdef".toCharArray();
            for (int i = 0; i < 16; i++) {
                int v = digest[i] & 0xFF;
                hex[i * 2] = digits[v >>> 4];
                hex[i * 2 + 1] = digits[v & 0x0F];
            }
            return new String(hex);
        } catch (Exception e) {
            throw new IllegalStateException(e);
        }
    }

    private static String formatHttpDate(long millis) {
        SimpleDateFormat fmt = new SimpleDateFormat("EEE, dd MMM yyyy HH:mm:ss 'GMT'", Locale.US);
        fmt.setTimeZone(TimeZone.getTimeZone("GMT"));
        return fmt.format(new Date(millis));
    }

    private static String contentTypeFor(String path) {
        int dot = path.lastIndexOf('.');
        String ext = dot >= 0 ? path.substring(dot + 1).toLowerCase(Locale.US) : "";
        switch (ext) {
            case "swf":
                return "application/x-shockwave-flash";
            case "xml":
                return "application/xml";
            case "json":
                return "application/json";
            case "png":
                return "image/png";
            case "jpg":
            case "jpeg":
                return "image/jpeg";
            case "gif":
                return "image/gif";
            case "mp3":
                return "audio/mpeg";
            case "txt":
                return "text/plain; charset=utf-8";
            case "html":
                return "text/html; charset=utf-8";
            case "js":
                return "application/javascript";
            case "css":
                return "text/css";
            default:
                return "application/octet-stream";
        }
    }

    private static String sanitizeJson(String s) {
        if (s == null) return "";
        return s.replace("\\", "\\\\").replace("\"", "\\\"").replace("\n", " ").replace("\r", " ");
    }

    static final class BloomFilter {
        private final int rounds;
        private final byte[] bits;

        private BloomFilter(int rounds, byte[] bits) {
            this.rounds = rounds;
            this.bits = bits;
        }

        static BloomFilter parse(String text) {
            String[] lines = text.split("\n");
            if (lines.length < 3) throw new IllegalArgumentException("Invalid bloom-path.data");
            int rounds = Integer.parseInt(lines[1].trim());
            byte[] bits = Base64.decode(lines[2].trim(), Base64.DEFAULT);
            if (rounds <= 0 || bits.length == 0) {
                throw new IllegalArgumentException("Empty bloom filter");
            }
            return new BloomFilter(rounds, bits);
        }

        long bitCount() {
            return (long) bits.length * 8L;
        }

        boolean contains(String key) {
            try {
                byte[] d = MessageDigest.getInstance("MD5").digest(key.getBytes(StandardCharsets.UTF_8));
                long w0 = uint32(d, 0);
                long w1 = uint32(d, 4);
                long w2 = uint32(d, 8);
                long w3 = uint32(d, 12);
                long hash = (w0 ^ w1) & 0xFFFFFFFFL;
                long step = (w2 ^ w3) & 0xFFFFFFFFL;
                long total = (long) bits.length * 8L;
                for (int i = 0; i < rounds; i++) {
                    int bit = (int) (hash % total);
                    if ((bits[bit >>> 3] & (1 << (bit & 7))) == 0) {
                        return false;
                    }
                    hash = (hash + step) & 0xFFFFFFFFL;
                }
                return true;
            } catch (Exception e) {
                return false;
            }
        }

        private static long uint32(byte[] b, int off) {
            return ((b[off] & 0xFFL) << 24)
                | ((b[off + 1] & 0xFFL) << 16)
                | ((b[off + 2] & 0xFFL) << 8)
                | (b[off + 3] & 0xFFL);
        }
    }
}
