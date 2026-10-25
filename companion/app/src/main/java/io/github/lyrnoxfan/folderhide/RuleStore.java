package io.github.lyrnoxfan.folderhide;

import android.content.Context;
import org.json.*;
import java.util.*;

final class RuleStore {
 static final String KEY="rules";
 static String read(Context c) { return c.getSharedPreferences("private_rules",Context.MODE_PRIVATE).getString(KEY,"{\"version\":1,\"rules\":[]}"); }
 static JSONObject validate(String text) throws JSONException {
  if(text.getBytes(java.nio.charset.StandardCharsets.UTF_8).length>131072) throw new JSONException("配置超过 128 KiB");
  JSONObject root=new JSONObject(text); if(root.getInt("version")!=1) throw new JSONException("需要 version=1");
  JSONArray rules=root.getJSONArray("rules"); if(rules.length()>PathPolicy.MAX_RULES) throw new JSONException("最多 256 条规则");
  Set<String> seen=new HashSet<>(); JSONArray clean=new JSONArray();
  for(int i=0;i<rules.length();i++) {
   JSONObject r=rules.getJSONObject(i); String pkg=r.getString("package");
   if(!PathPolicy.validPackage(pkg)) throw new JSONException("无效或不允许的包名");
   PathPolicy.Rule rule;
   try { rule=new PathPolicy.Rule(r.getString("path"),r.getBoolean("directory")); } catch(IllegalArgumentException e){throw new JSONException(e.getMessage());}
   if(!seen.add(pkg+"\n"+rule.path)) throw new JSONException("重复规则");
   clean.put(new JSONObject().put("package",pkg).put("path",rule.path).put("directory",rule.directory));
  }
  return new JSONObject().put("version",1).put("rules",clean);
 }
 static boolean save(Context c,String text) throws JSONException { return c.getSharedPreferences("private_rules",0).edit().putString(KEY,validate(text).toString()).commit(); }
 static JSONArray forPackage(Context c,String pkg) throws JSONException {
  JSONArray all=new JSONObject(read(c)).getJSONArray("rules"), out=new JSONArray();
  for(int i=0;i<all.length();i++){JSONObject r=all.getJSONObject(i);if(pkg.equals(r.getString("package")))out.put(new JSONObject().put("path",r.getString("path")).put("directory",r.getBoolean("directory")));}
  return out;
 }
}
