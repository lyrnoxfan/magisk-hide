package io.github.lyrnoxfan.folderhide;
import junit.framework.TestCase;
import androidx.test.platform.app.InstrumentationRegistry;
import android.content.Context;
import org.json.*;

public class StoreIntegrationTest extends TestCase {
 private Context c;
 @Override public void setUp()throws Exception{super.setUp();c=InstrumentationRegistry.getInstrumentation().getTargetContext();c.getSharedPreferences("private_rules",0).edit().clear().commit();}
 @Override public void tearDown()throws Exception{c.getSharedPreferences("private_rules",0).edit().clear().commit();super.tearDown();}
 private String json(String pkg,String p){return "{\"version\":1,\"rules\":[{\"package\":\""+pkg+"\",\"path\":\""+p+"\",\"directory\":true}]}";}
 public void testProviderVisibilityGrant(){
  c.grantUriPermission("io.github.lyrnoxfan.fhfixture",RuleAccess.URI,android.content.Intent.FLAG_GRANT_READ_URI_PERMISSION);
  c.grantUriPermission("io.github.lyrnoxfan.fhfixture.control",RuleAccess.URI,android.content.Intent.FLAG_GRANT_READ_URI_PERMISSION);
 }
 public void testMissingTargetGrantWarning()throws Exception{
  assertTrue(RuleStore.save(c,json("com.not.installed.fixture","/data/local/tmp/test")));
  assertTrue(RuleAccess.refresh(c).contains("com.not.installed.fixture"));
 }
 public void testSaveReadIsolation()throws Exception{
  assertTrue(RuleStore.save(c,json("com.fixture.selected","/storage/emulated/0/Download/private")));
  assertEquals(1,RuleStore.forPackage(c,"com.fixture.selected").length());assertEquals(0,RuleStore.forPackage(c,"com.fixture.control").length());
  assertTrue(RuleStore.save(c,"{\"version\":1,\"rules\":[]}"));assertEquals(0,RuleStore.forPackage(c,"com.fixture.selected").length());
 }
 public void testRejectedUpdatePreservesOld()throws Exception{
  assertTrue(RuleStore.save(c,json("com.fixture.selected","/storage/emulated/0/Download/private")));String old=RuleStore.read(c);
  for(String s:new String[]{"bad","{\"version\":2,\"rules\":[]}",json("com.fixture.selected","/data/adb/private"),json("android","/data/local/tmp/file")}){try{RuleStore.save(c,s);fail("accepted bad rule");}catch(JSONException expected){}assertEquals(old,RuleStore.read(c));}
 }
 public void testDuplicateAndAlias()throws Exception{
  String s=json("com.fixture.selected","/sdcard/Download/private");assertEquals("/storage/emulated/0/Download/private",RuleStore.validate(s).getJSONArray("rules").getJSONObject(0).getString("path"));
  JSONObject root=new JSONObject(s);JSONArray a=root.getJSONArray("rules");a.put(new JSONObject(a.getJSONObject(0).toString()));try{RuleStore.validate(root.toString());fail();}catch(JSONException expected){}
 }
 public void testPrivateStorage()throws Exception{
  assertTrue(RuleStore.save(c,json("com.fixture.selected","/data/local/tmp/file")));
  java.io.File prefs=new java.io.File(c.getApplicationInfo().dataDir,"shared_prefs/private_rules.xml");android.system.StructStat st=android.system.Os.stat(prefs.getPath());assertEquals(0,st.st_mode & 0007);
 }
}
