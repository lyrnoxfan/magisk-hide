package io.github.lyrnoxfan.folderhide;

import android.app.Application;
import android.content.Context;
import android.net.Uri;
import android.os.Bundle;
import android.system.ErrnoException;
import android.system.OsConstants;
import de.robv.android.xposed.*;
import de.robv.android.xposed.callbacks.XC_LoadPackage;
import java.io.*;
import java.lang.reflect.Member;
import java.nio.file.*;
import java.util.*;
import java.util.stream.Stream;
import org.json.*;

public final class HookEntry implements IXposedHookLoadPackage {
 private static final String SELF="io.github.lyrnoxfan.folderhide";
 private static final ThreadLocal<Boolean> BUSY=ThreadLocal.withInitial(()->false);
 private static volatile List<PathPolicy.Rule> rules=Collections.emptyList();
 private static boolean started;
 private static native int configureNative(String[] paths,boolean[] dirs);
 
 private static void log(String msg){XposedBridge.log("FolderHide: "+msg);}
 @Override public void handleLoadPackage(XC_LoadPackage.LoadPackageParam p){
  if(p.packageName.equals(SELF)||p.packageName.equals("android")||p.appInfo==null||p.appInfo.uid<10000)return;
  // Framework scope is necessary but not sufficient: provider returns only this UID/package's chosen rules.
  XposedHelpers.findAndHookMethod(Application.class,"attach",Context.class,new XC_MethodHook(){
   @Override protected void beforeHookedMethod(MethodHookParam h){
    synchronized(HookEntry.class){if(started)return;started=true;}
    Context context=(Context)h.args[0];
    try{
     Bundle snapshot=context.getContentResolver().call(Uri.parse("content://"+SELF+".rules"),"snapshot",p.packageName,null);
     if(snapshot==null||snapshot.getInt("version")!=1)throw new IOException("Missing/versioned provider snapshot");
     JSONArray a=new JSONArray(snapshot.getString("rules","[]"));if(a.length()>PathPolicy.MAX_RULES)throw new IOException("Oversized snapshot");
     List<PathPolicy.Rule> loaded=new ArrayList<>();
     for(int i=0;i<a.length();i++){JSONObject r=a.getJSONObject(i);PathPolicy.Rule rule=new PathPolicy.Rule(r.getString("path"),r.getBoolean("directory")); loaded.add(rule);
      String canonical=new File(rule.path).getCanonicalPath();
      if(!PathPolicy.normalize(canonical).equals(rule.path)){
       if(!PathPolicy.allowed(PathPolicy.normalize(canonical)))throw new IOException("Rule symlink escapes supported storage");
       loaded.add(new PathPolicy.Rule(canonical,rule.directory));
      }}
     rules=Collections.unmodifiableList(loaded);
     if(loaded.isEmpty()){log("no rules for "+p.processName+"; unchanged");return;}
     installJava();
     try{System.loadLibrary("folderhide");String[]paths=new String[loaded.size()];boolean[]dirs=new boolean[paths.length];for(int i=0;i<paths.length;i++){paths[i]=loaded.get(i).path;dirs[i]=loaded.get(i).directory;}
      int count=configureNative(paths,dirs);log("native hooks installed="+count+" (<=0 means native unavailable; Java-only)");
     }catch(Throwable t){log("native unavailable; Java-only: "+t.getClass().getSimpleName());}
     log("rules loaded for "+p.processName+", count="+loaded.size()+"; no device-effect claim");
    }catch(Throwable t){rules=Collections.emptyList();log("configuration unavailable for "+p.processName+"; unchanged: "+t.getClass().getSimpleName());}
   }
  });
 }
 private static boolean hidden(String raw){
  List<PathPolicy.Rule> current=rules;
  if(raw==null||current.isEmpty()||BUSY.get())return false;
  BUSY.set(true);
  try{
   File f=null;String absolute=raw;
   if(!raw.startsWith("/")){f=new File(raw);absolute=f.getAbsolutePath();}
   // Reject unrelated private-app/system paths before normalization or filesystem resolution.
   if(!PathPolicy.mayMatch(current,absolute))return false;
   if(PathPolicy.hidden(current,absolute))return true;
   try{if(f==null)f=new File(raw);return PathPolicy.hidden(current,f.getCanonicalPath());}catch(IOException e){return false;}
  }finally{BUSY.set(false);}
 }
 private static String path(Object o){if(o instanceof File)return((File)o).getPath();if(o instanceof String)return(String)o;if(o instanceof Path)return o.toString();return null;}
 private static boolean hiddenArgument(Object[]args){for(Object a:args){String p=path(a);if(p!=null&&hidden(p))return true;}return false;}
 private static int javaHooks=0; private static long hits=0;
 private static void hit(){if(++hits==1)log("first Java file-view interception");}
 private static void hookFile(String name,Object result){
  javaHooks+=XposedBridge.hookAllMethods(File.class,name,new XC_MethodHook(){@Override protected void beforeHookedMethod(MethodHookParam p){if(hidden(((File)p.thisObject).getPath())||((name.equals("renameTo"))&&hiddenArgument(p.args))){hit();p.setResult(result);}}}).size();
 }
 private static void installJava(){
  for(String m:new String[]{"exists","isFile","isDirectory","canRead","canWrite","canExecute","delete","mkdir","mkdirs","renameTo","setReadable","setWritable","setExecutable","setReadOnly","setLastModified"})hookFile(m,false);
  hookFile("length",0L);hookFile("lastModified",0L);
  javaHooks+=XposedBridge.hookAllMethods(File.class,"createNewFile",new XC_MethodHook(){@Override protected void beforeHookedMethod(MethodHookParam p){if(hidden(((File)p.thisObject).getPath())){hit();p.setThrowable(new IOException("No such file or directory"));}}}).size();
  for(String name:new String[]{"list","listFiles"})javaHooks+=XposedBridge.hookAllMethods(File.class,name,new XC_MethodHook(){
   @Override protected void beforeHookedMethod(MethodHookParam p){if(hidden(((File)p.thisObject).getPath())){hit();p.setResult(null);return;}
    for(int i=0;i<p.args.length;i++){
     if(p.args[i] instanceof FilenameFilter){FilenameFilter original=(FilenameFilter)p.args[i];p.args[i]=(FilenameFilter)(dir,n)->!hidden(new File(dir,n).getPath())&&original.accept(dir,n);}
     else if(p.args[i] instanceof FileFilter){FileFilter original=(FileFilter)p.args[i];p.args[i]=(FileFilter)file->!hidden(file.getPath())&&original.accept(file);}
    }
   }
   @Override protected void afterHookedMethod(MethodHookParam p){if(p.hasThrowable()||BUSY.get())return;Object out=p.getResult();if(out instanceof String[]){File parent=(File)p.thisObject;List<String>keep=new ArrayList<>();for(String n:(String[])out)if(!hidden(new File(parent,n).getPath()))keep.add(n);p.setResult(keep.toArray(new String[0]));}else if(out instanceof File[]){List<File>keep=new ArrayList<>();for(File f:(File[])out)if(!hidden(f.getPath()))keep.add(f);p.setResult(keep.toArray(new File[0]));}}
  }).size();
  XC_MethodHook ctor=new XC_MethodHook(){@Override protected void beforeHookedMethod(MethodHookParam p){if(hiddenArgument(p.args)){hit();p.setThrowable(new FileNotFoundException("No such file or directory"));}}};
  for(Class<?> c:new Class<?>[]{FileInputStream.class,FileOutputStream.class,RandomAccessFile.class})javaHooks+=XposedBridge.hookAllConstructors(c,ctor).size();
  for(String name:new String[]{"exists","notExists","isDirectory","isRegularFile","isReadable","isWritable","isExecutable","isHidden","size","getLastModifiedTime","readAttributes","getAttribute","newInputStream","newOutputStream","newByteChannel","readAllBytes","readAllLines","readString","newBufferedReader","newBufferedWriter","createFile","createDirectory","createDirectories","delete","deleteIfExists","copy","move","newDirectoryStream","list","walk","find"}) {
   javaHooks+=XposedBridge.hookAllMethods(Files.class,name,new XC_MethodHook(){
    @Override protected void beforeHookedMethod(MethodHookParam p){
     if(p.args.length>0 && p.args[0] instanceof Path && hiddenArgument(p.args)) {
      hit();if(name.equals("notExists"))p.setResult(true);
      else if(Arrays.asList("exists","isDirectory","isRegularFile","isReadable","isWritable","isExecutable","isHidden").contains(name))p.setResult(false);
      else p.setThrowable(new NoSuchFileException(((Path)p.args[0]).toString()));
     }
    }
    @Override protected void afterHookedMethod(MethodHookParam p){
     if(p.hasThrowable()||BUSY.get())return;
     Object value=p.getResult();
     if(value instanceof DirectoryStream){
      @SuppressWarnings("unchecked") DirectoryStream<Path> source=(DirectoryStream<Path>)value;
      p.setResult(new DirectoryStream<Path>(){
       public Iterator<Path> iterator(){Iterator<Path> input=source.iterator();return new Iterator<Path>(){Path next;boolean ready;private void advance(){while(!ready&&input.hasNext()){Path candidate=input.next();if(!hidden(candidate.toString())){next=candidate;ready=true;}}}public boolean hasNext(){advance();return ready;}public Path next(){advance();if(!ready)throw new NoSuchElementException();ready=false;return next;}};}
       public void close()throws IOException{source.close();}
      });
     }else if(value instanceof Stream && Arrays.asList("list","walk","find").contains(name)){
      @SuppressWarnings("unchecked") Stream<Path> source=(Stream<Path>)value;p.setResult(source.filter(v->!hidden(v.toString())));
     }
    }
   }).size();
  }
  // Android's Os façade covers NIO and java.io paths that pass through libcore.
  XC_MethodHook os=new XC_MethodHook(){@Override protected void beforeHookedMethod(MethodHookParam p){if(hiddenArgument(p.args)){hit();p.setThrowable(new ErrnoException(p.method.getName(),OsConstants.ENOENT));}}};
  for(String cls:new String[]{"libcore.io.Linux"})try{Class<?> c=XposedHelpers.findClass(cls,null);for(String m:new String[]{"open","access","stat","lstat","readlink","realpath","mkdir","remove","unlink","rename"})javaHooks+=XposedBridge.hookAllMethods(c,m,os).size();}catch(Throwable t){log("optional libcore hooks unavailable: "+cls);}
  log("Java hooks installed="+javaHooks+"; applies after Application.attach, restart all target processes after edits");
 }
}
