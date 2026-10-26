package io.github.lyrnoxfan.folderhide;

import java.util.ArrayDeque;
import java.util.Arrays;
import java.util.List;

/** Pure policy shared by management and hooks; matching never changes a file. */
public final class PathPolicy {
    public static final int MAX_RULES = 256;
    public static final class Rule {
        public final String path; public final boolean directory;
        public Rule(String p, boolean d) { path = normalize(p); directory = d; if (!allowed(path)) throw new IllegalArgumentException("仅允许用户存储子路径或 /data/local/tmp 测试子路径"); }
    }
    public static String normalize(String path) {
        if (path == null || !path.startsWith("/") || path.getBytes(java.nio.charset.StandardCharsets.UTF_8).length > 4095) throw new IllegalArgumentException("需要绝对路径，最长 4095 UTF-8 字节");
        for (int i=0;i<path.length();i++) if (path.charAt(i)<32 || path.charAt(i)==127 || path.charAt(i)=='\\') throw new IllegalArgumentException("路径含不支持字符");
        ArrayDeque<String> parts = new ArrayDeque<>();
        for (String part : path.split("/")) { if(part.isEmpty() || part.equals(".")) continue; if(part.equals("..")) { if(!parts.isEmpty()) parts.removeLast(); } else parts.add(part); }
        String p = "/" + String.join("/", parts);
        if (p.equals("/sdcard") || p.startsWith("/sdcard/")) p="/storage/emulated/0"+p.substring(7);
        if (p.equals("/storage/self/primary") || p.startsWith("/storage/self/primary/")) p="/storage/emulated/0"+p.substring(21);
        // Android exposes the same emulated-storage tree through these FUSE mount paths.
        String[] segments = p.split("/");
        if (segments.length >= 5 && segments[1].equals("mnt") && segments[2].equals("user") && segments[4].equals("primary") && segments[3].matches("[0-9]+")) {
            p = "/storage/emulated/" + segments[3] + suffix(segments, 5);
        } else if (segments.length >= 6 && segments[1].equals("mnt") && segments[2].equals("runtime") &&
                Arrays.asList("default", "read", "write").contains(segments[3]) && segments[4].equals("emulated") && segments[5].matches("[0-9]+")) {
            p = "/storage/emulated/" + segments[5] + suffix(segments, 6);
        } else if (segments.length >= 6 && segments[1].equals("mnt") && segments[2].equals("pass_through") &&
                segments[4].equals("emulated") && segments[3].matches("[0-9]+" ) && segments[5].matches("[0-9]+")) {
            p = "/storage/emulated/" + segments[5] + suffix(segments, 6);
        } else if (segments.length >= 4 && segments[1].equals("data") && segments[2].equals("media") && segments[3].matches("[0-9]+")) {
            p = "/storage/emulated/" + segments[3] + suffix(segments, 4);
        }
        return p;
    }
    private static String suffix(String[] parts, int from) {
        StringBuilder out = new StringBuilder();
        for (int i=from;i<parts.length;i++) if (!parts[i].isEmpty()) out.append('/').append(parts[i]);
        return out.toString();
    }
    public static boolean allowed(String p) {
        // Root /Download etc are intentionally rejected: two components beneath the user root.
        if (p.startsWith("/data/local/tmp/")) return p.length()>16;
        if(!p.startsWith("/storage/emulated/")) return false;
        String[] s=p.substring(18).split("/");
        return s.length>=3 && s[0].matches("[0-9]+") && !s[1].isEmpty() && !s[2].isEmpty();
    }
    /** Fast lexical gate before normalization or canonical filesystem resolution. */
    public static boolean mayMatch(List<Rule> rules, String raw) {
        if (rules == null || rules.isEmpty() || raw == null || !raw.startsWith("/")) return false;
        boolean managedAlias = raw.startsWith("/storage/") || raw.equals("/sdcard") || raw.startsWith("/sdcard/") ||
                raw.startsWith("/mnt/user/") || raw.startsWith("/mnt/runtime/") || raw.startsWith("/mnt/pass_through/") ||
                raw.startsWith("/data/media/") || raw.startsWith("/data/local/tmp/");
        if (!managedAlias) return false;
        // Keep canonical alias detection inside supported storage roots. Private app
        // paths are rejected above, but a storage sibling may be a symlink.
        return true;
    }
    public static boolean validPackage(String p) { return p != null && p.length()<=255 && p.matches("[A-Za-z][A-Za-z0-9_]*(\\.[A-Za-z][A-Za-z0-9_]*)+") && !p.equals("io.github.lyrnoxfan.folderhide"); }
    public static boolean hidden(List<Rule> rules, String p) {
        try { p=normalize(p); } catch (IllegalArgumentException e) { return false; }
        for(Rule r:rules) if(p.equals(r.path) || (r.directory && p.startsWith(r.path+"/"))) return true;
        return false;
    }
    private PathPolicy() {}
}
