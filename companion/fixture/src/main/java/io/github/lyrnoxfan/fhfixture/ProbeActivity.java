package io.github.lyrnoxfan.fhfixture;
import android.app.Activity;
import android.os.Bundle;
import android.widget.*;
import android.content.*;
import android.net.Uri;
import java.io.*;
import java.nio.file.*;
import java.util.Arrays;

public class ProbeActivity extends Activity {
 static {System.loadLibrary("fhprobe");}
 static native String probe(String path);
 @Override public void onCreate(Bundle b){super.onCreate(b);LinearLayout l=new LinearLayout(this);l.setOrientation(1);setContentView(l);
  TextView result=new TextView(this);l.addView(result);String path="/storage/emulated/0/Download/folderhide-fixture/secret/data.txt";
  File f=new File(path);StringBuilder text=new StringBuilder("process="+android.os.Process.myPid()+"\nJava exists="+f.exists()+"\nJava parent list="+Arrays.toString(f.getParentFile().getParentFile().list())+"\n");
  try(FileInputStream in=new FileInputStream(f)){text.append("Java read=").append(in.read()).append('\n');}catch(Exception e){text.append("Java read error=").append(e.getClass().getSimpleName()).append('\n');}
  try{text.append("NIO exists=").append(Files.exists(f.toPath())).append('\n');try(java.util.stream.Stream<Path>s=Files.list(f.getParentFile().getParentFile().toPath())){text.append("NIO list=").append(s.map(Object::toString).collect(java.util.stream.Collectors.joining(","))).append('\n');}}catch(Exception e){text.append("NIO error=").append(e.getClass().getSimpleName()).append('\n');}
  text.append(probe(path));
  try{Bundle snapshot=getContentResolver().call(Uri.parse("content://io.github.lyrnoxfan.folderhide.rules"),"snapshot",getPackageName(),null);text.append("provider self snapshot=").append(snapshot!=null).append('\n');}catch(Exception e){text.append("provider self error=").append(e.getClass().getSimpleName()).append('\n');}
  try{getContentResolver().call(Uri.parse("content://io.github.lyrnoxfan.folderhide.rules"),"snapshot","com.someone.else",null);text.append("ERROR spoof accepted\n");}catch(SecurityException e){text.append("spoof rejected\n");}catch(Exception e){text.append("spoof unavailable=").append(e.getClass().getSimpleName()).append('\n');}
  result.setText(text.toString());android.util.Log.i("FolderHideFixture",text.toString());
  Button remote=new Button(this);remote.setText("独立进程重复探测");remote.setOnClickListener(v->startActivity(new Intent(this,RemoteActivity.class)));l.addView(remote);
 }
}
