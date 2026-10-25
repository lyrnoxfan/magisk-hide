package io.github.lyrnoxfan.folderhide;
import android.content.*;
import android.net.Uri;
import org.json.*;
import java.util.*;

/** Explicit read URI grants also establish provider visibility on Android 11+.
 * The provider still authenticates the UID and only returns that package's rules.
 * No world-readable files or write grants are used. Grants reapply after unlock/boot. */
final class RuleAccess {
 static final Uri URI=Uri.parse("content://io.github.lyrnoxfan.folderhide.rules");
 static String refresh(Context c){
  Set<String> targets=new HashSet<>();StringBuilder warnings=new StringBuilder();
  try{
   JSONArray a=new JSONObject(RuleStore.read(c)).getJSONArray("rules");
   for(int i=0;i<a.length();i++)targets.add(a.getJSONObject(i).getString("package"));
   Set<String> previous=c.getSharedPreferences("grants",0).getStringSet("packages",Collections.emptySet());
   for(String pkg:previous)if(!targets.contains(pkg))c.revokeUriPermission(pkg,URI,Intent.FLAG_GRANT_READ_URI_PERMISSION);
   for(String pkg:targets)try{
    c.getPackageManager().getApplicationInfo(pkg,0);
    c.grantUriPermission(pkg,URI,Intent.FLAG_GRANT_READ_URI_PERMISSION);
   }catch(Exception e){warnings.append("\n未建立规则读取授权：").append(pkg).append("（目标未安装或授权失败；安装后重新打开本模块）。");}
   if(!c.getSharedPreferences("grants",0).edit().putStringSet("packages",targets).commit())warnings.append("\n授权清单持久化失败；重新打开本模块核对。");
  }catch(Exception e){warnings.append("\n规则授权更新失败：").append(e.getClass().getSimpleName());}
  return warnings.toString();
 }
}
