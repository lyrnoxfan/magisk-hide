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
        return p;
    }
    public static boolean allowed(String p) {
        // Root /Download etc are intentionally rejected: two components beneath the user root.
        if (p.startsWith("/data/local/tmp/")) return p.length()>16;
        if(!p.startsWith("/storage/emulated/")) return false;
        String[] s=p.substring(18).split("/");
        return s.length>=3 && s[0].matches("[0-9]+") && !s[1].isEmpty() && !s[2].isEmpty();
    }
    public static boolean validPackage(String p) { return p != null && p.length()<=255 && p.matches("[A-Za-z][A-Za-z0-9_]*(\\.[A-Za-z][A-Za-z0-9_]*)+") && !p.equals("io.github.lyrnoxfan.folderhide"); }
    public static boolean hidden(List<Rule> rules, String p) {
        try { p=normalize(p); } catch (IllegalArgumentException e) { return false; }
        for(Rule r:rules) if(p.equals(r.path) || (r.directory && p.startsWith(r.path+"/"))) return true;
        return false;
    }
    private PathPolicy() {}
}
