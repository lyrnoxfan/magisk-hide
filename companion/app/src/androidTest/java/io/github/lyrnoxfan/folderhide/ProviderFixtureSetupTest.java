package io.github.lyrnoxfan.folderhide;
import junit.framework.TestCase;
import androidx.test.platform.app.InstrumentationRegistry;
import android.content.Context;
import android.content.Intent;

/** Explicitly invoked by the IPC harness, never a production IPC write API. */
public class ProviderFixtureSetupTest extends TestCase {
 private Context c(){return InstrumentationRegistry.getInstrumentation().getTargetContext();}
 public void testSeedSelected()throws Exception{
  assertTrue(RuleStore.save(c(),"{\"version\":1,\"rules\":[{\"package\":\"io.github.lyrnoxfan.fhfixture\",\"path\":\"/data/local/tmp/provider-fixture/private\",\"directory\":true}]}"));
  assertEquals("",RuleAccess.refresh(c()));
  c().grantUriPermission("io.github.lyrnoxfan.fhfixture.control",RuleAccess.URI,Intent.FLAG_GRANT_READ_URI_PERMISSION);
 }
 public void testClear()throws Exception{assertTrue(RuleStore.save(c(),"{\"version\":1,\"rules\":[]}"));RuleAccess.refresh(c());c().revokeUriPermission("io.github.lyrnoxfan.fhfixture.control",RuleAccess.URI,Intent.FLAG_GRANT_READ_URI_PERMISSION);}
}
