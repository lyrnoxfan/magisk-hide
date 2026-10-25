package io.github.lyrnoxfan.folderhide;
import android.content.*;
import android.database.Cursor;
import android.net.Uri;
import android.os.*;
import org.json.*;

/** No paths are world-readable and there is deliberately no IPC mutation surface. */
public final class RulesProvider extends ContentProvider {
 public boolean onCreate(){return true;}
 @Override public Bundle call(String method,String pkg,Bundle extras){
  if(!"snapshot".equals(method)||!PathPolicy.validPackage(pkg)) throw new SecurityException("Unsupported request");
  int uid=Binder.getCallingUid(); String[] packages=getContext().getPackageManager().getPackagesForUid(uid);
  // Shared UIDs cannot identify an individual package, so reject them rather than disclose another package's rules.
  if(uid/100000 != android.os.Process.myUid()/100000 || packages==null || packages.length!=1 || !pkg.equals(packages[0])) throw new SecurityException("Caller/package/user mismatch or shared UID");
  Bundle out=new Bundle();
  try {out.putString("rules",RuleStore.forPackage(getContext(),pkg).toString());out.putInt("version",1);}catch(JSONException e){throw new IllegalStateException("Invalid saved configuration",e);}
  return out;
 }
 public Cursor query(Uri u,String[]p,String s,String[]a,String o){throw new SecurityException("Use authenticated snapshot");}
 public String getType(Uri u){return null;}
 public Uri insert(Uri u,ContentValues v){throw new SecurityException("Read only");}
 public int update(Uri u,ContentValues v,String s,String[]a){throw new SecurityException("Read only");}
 public int delete(Uri u,String s,String[]a){throw new SecurityException("Read only");}
}
