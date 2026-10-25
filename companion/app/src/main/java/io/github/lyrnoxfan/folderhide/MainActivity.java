package io.github.lyrnoxfan.folderhide;
import android.app.*;
import android.os.Bundle;
import android.content.*;
import android.widget.*;
import org.json.*;
import java.io.*;

public final class MainActivity extends Activity {
 private EditText editor; private TextView status; private static final int IMPORT=1,EXPORT=2;
 @Override public void onCreate(Bundle b){super.onCreate(b);
  LinearLayout l=new LinearLayout(this);l.setOrientation(LinearLayout.VERTICAL);l.setPadding(32,32,32,32);
  ScrollView scroll=new ScrollView(this);scroll.addView(l);setContentView(scroll);
  String grants=RuleAccess.refresh(this);
  TextView title=new TextView(this);title.setText("FolderHide · 分应用隐私视图");title.setTextSize(24);l.addView(title);
  TextView guide=new TextView(this);guide.setText("1. 在 LSPosed 中启用本模块，只勾选目标应用（不要勾系统框架）。\n2. 配置下方规则并保存，然后彻底停止并重启目标应用的所有进程。\n3. KSU 全局规则会影响未选中应用，请先停用同一路径的全局规则。\n\n规则为进程启动快照，不热更新。仅普通存储路径，不隐藏 root，不保证覆盖直接系统调用、其他进程代读或缓存。配置读取失败时不拦截，并在 LSPosed 日志报错；“保存成功”不代表拦截已生效。\n\n包名按目标应用填写；directory=true 隐藏目录及后代，false 仅隐藏该路径。删除对应项并保存、重启目标应用即可恢复。原文件不会被本模块删除。");l.addView(guide);
  editor=new EditText(this);editor.setMinLines(10);editor.setGravity(android.view.Gravity.TOP);editor.setText(RuleStore.read(this));editor.setTypeface(android.graphics.Typeface.MONOSPACE);editor.setTextSize(13);l.addView(editor);
  Button sample=new Button(this);sample.setText("插入测试示例（不自动保存）");sample.setOnClickListener(v->editor.setText("{\"version\":1,\"rules\":[{\"package\":\"io.github.lyrnoxfan.fhfixture\",\"path\":\"/storage/emulated/0/Download/folderhide-fixture/secret\",\"directory\":true}]}"));l.addView(sample);
  Button save=new Button(this);save.setText("校验并保存");save.setOnClickListener(v->{try{String clean=RuleStore.validate(editor.getText().toString()).toString(2);if(!RuleStore.save(this,clean))throw new IOException("存储提交失败，不能确认规则已持久化，请重新打开核对");editor.setText(clean);status.setText("已保存；须重启目标应用全部进程。请用选中/未选中应用的实际读取结果验收。"+RuleAccess.refresh(this));}catch(Exception e){status.setText("未保存："+e.getMessage());}});l.addView(save);
  Button imp=new Button(this);imp.setText("导入 JSON / KSU 导出规则（仅预览）");imp.setOnClickListener(v->{Intent i=new Intent(Intent.ACTION_OPEN_DOCUMENT).setType("*/*").addCategory(Intent.CATEGORY_OPENABLE);startActivityForResult(i,IMPORT);});l.addView(imp);
  Button exp=new Button(this);exp.setText("导出当前已保存规则");exp.setOnClickListener(v->{Intent i=new Intent(Intent.ACTION_CREATE_DOCUMENT).setType("application/json").putExtra(Intent.EXTRA_TITLE,"folderhide-app-rules.json");startActivityForResult(i,EXPORT);});l.addView(exp);
  status=new TextView(this);status.setText(grants);l.addView(status);
 }
 @Override protected void onActivityResult(int req,int result,Intent data){super.onActivityResult(req,result,data);if(result!=RESULT_OK||data==null)return;try{
  if(req==IMPORT){ByteArrayOutputStream bytes=new ByteArrayOutputStream();try(InputStream in=getContentResolver().openInputStream(data.getData())){byte[]buf=new byte[4096];int n;while((n=in.read(buf))!=-1){bytes.write(buf,0,n);if(bytes.size()>131072)throw new IOException("文件超过128 KiB");}}
   String text=bytes.toString("UTF-8");if(text.startsWith("#folderhide-v1|"))text=importKsu(text);
   editor.setText(RuleStore.validate(text).toString(2));status.setText("已载入预览，尚未保存。确认包名后点校验并保存。");
  }else if(req==EXPORT){try(OutputStream out=getContentResolver().openOutputStream(data.getData(),"wt")){out.write(RuleStore.read(this).getBytes(java.nio.charset.StandardCharsets.UTF_8));}status.setText("已导出保存的规则，文件包含应用包名和路径，请妥善保管。");}
 }catch(Exception e){status.setText("操作失败："+e.getMessage());}}
 private String importKsu(String text)throws JSONException{
  JSONArray out=new JSONArray();for(String line:text.split("\n")){if(line.startsWith("#")||line.isEmpty())continue;String[]f=line.split("\\|",-1);if(f.length!=9)throw new JSONException("KSU数据库格式错误");
   // Never guess a target package or silently convert global masks.
   if(!"app_specific".equals(f[4])||!"1".equals(f[3]))continue;
   for(String pkg:f[5].split(","))out.put(new JSONObject().put("package",pkg).put("path",f[1]).put("directory","directory".equals(f[2])));
  }if(out.length()==0)throw new JSONException("没有启用且带包名的分应用规则；全局规则不能自动转换，请手动填写包名");
  return new JSONObject().put("version",1).put("rules",out).toString();
 }
}
