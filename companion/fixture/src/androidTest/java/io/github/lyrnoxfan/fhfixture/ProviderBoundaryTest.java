package io.github.lyrnoxfan.fhfixture;
import junit.framework.TestCase;
import androidx.test.platform.app.InstrumentationRegistry;
import android.content.*;
import android.net.Uri;
import android.os.Bundle;

/** Runs as a separate installed APK/UID, not as the provider owner. No framework/hook claims. */
public class ProviderBoundaryTest extends TestCase {
 private final Uri uri=Uri.parse("content://io.github.lyrnoxfan.folderhide.rules");
 private ContentResolver resolver(){return InstrumentationRegistry.getInstrumentation().getTargetContext().getContentResolver();}
 public void testOwnSnapshot(){Bundle b=resolver().call(uri,"snapshot",InstrumentationRegistry.getInstrumentation().getTargetContext().getPackageName(),null);assertNotNull(b);assertEquals(1,b.getInt("version"));try{org.json.JSONArray a=new org.json.JSONArray(b.getString("rules"));boolean selected=InstrumentationRegistry.getInstrumentation().getTargetContext().getPackageName().equals("io.github.lyrnoxfan.fhfixture");assertEquals(selected?1:0,a.length());if(selected)assertEquals("/data/local/tmp/provider-fixture/private",a.getJSONObject(0).getString("path"));}catch(org.json.JSONException e){throw new AssertionError(e);}}
 public void testSpoofRejected(){try{resolver().call(uri,"snapshot","com.another.app",null);fail("spoof accepted");}catch(SecurityException expected){}}
 public void testNoWriteSurface(){
  try{resolver().insert(uri,new ContentValues());fail("insert accepted");}catch(SecurityException expected){}
  try{resolver().update(uri,new ContentValues(),null,null);fail("update accepted");}catch(SecurityException expected){}
  try{resolver().delete(uri,null,null);fail("delete accepted");}catch(SecurityException expected){}
  try{resolver().call(uri,"save","io.github.lyrnoxfan.fhfixture",new Bundle());fail("call save accepted");}catch(SecurityException expected){}
 }
 public void testNoQueryEnumeration(){try{resolver().query(uri,null,null,null,null);fail("query accepted");}catch(SecurityException expected){}}
}
