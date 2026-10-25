package io.github.lyrnoxfan.folderhide;
import org.junit.Test;
import static org.junit.Assert.*;
import java.util.*;
public class PathPolicyTest {
 @Test public void boundaries(){
  List<PathPolicy.Rule>r=Arrays.asList(new PathPolicy.Rule("/storage/emulated/0/Download/private",true));
  for(String p:Arrays.asList("/storage/emulated/0/Download/private","/sdcard/Download/private/a","/storage/self/primary/Download/private/a","/storage/emulated/0/Download/other/../private/a","/storage/emulated/0//Download/private/./a"))assertTrue(p,PathPolicy.hidden(r,p));
  for(String p:Arrays.asList("/storage/emulated/0/Download/private2","/storage/emulated/0/Download","/storage/emulated/10/Download/private","/data/adb/private","relative"))assertFalse(p,PathPolicy.hidden(r,p));
 }
 @Test public void fileOnly(){List<PathPolicy.Rule>r=Arrays.asList(new PathPolicy.Rule("/data/local/tmp/fixture/private",false));assertTrue(PathPolicy.hidden(r,"/data/local/tmp/fixture/private"));assertFalse(PathPolicy.hidden(r,"/data/local/tmp/fixture/private/a"));}
 @Test public void rootsAndUnsafe(){for(String p:Arrays.asList("/","/data/adb/private","/proc/self/maps","/storage/emulated/0","/storage/emulated/0/Download","/sdcard/Download/../../../../etc/passwd","/data/local/tmp/","/data/local/tmp/a\nb")){try{new PathPolicy.Rule(p,true);fail(p);}catch(IllegalArgumentException expected){}}}
 @Test public void packages(){for(String p:Arrays.asList("io.github.example","com.demo.app_name","com.app.z1"))assertTrue(PathPolicy.validPackage(p));for(String p:Arrays.asList("android","bad/package","com..app","com.app;bad","io.github.lyrnoxfan.folderhide"))assertFalse(PathPolicy.validPackage(p));}
 @Test public void utf8ByteLimit(){String p="/data/local/tmp/"+String.join("", Collections.nCopies(1400,"私"));try{new PathPolicy.Rule(p,true);fail("overlong UTF8 path");}catch(IllegalArgumentException expected){}}
 @Test public void emptyRules(){assertFalse(PathPolicy.hidden(Collections.emptyList(),"/storage/emulated/0/Download/private"));}
 @Test public void fuzzBoundary(){Random rng=new Random(20261026);for(int i=0;i<500;i++){String name="case"+rng.nextInt(100000);String path="/storage/emulated/0/Download/"+name;List<PathPolicy.Rule>r=Arrays.asList(new PathPolicy.Rule(path,true));assertTrue(PathPolicy.hidden(r,path+"/child"));assertFalse(PathPolicy.hidden(r,path+"-sibling/child"));}}
}
