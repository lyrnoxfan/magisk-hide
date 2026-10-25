package io.github.lyrnoxfan.folderhide;
import android.content.*;
public final class GrantReceiver extends BroadcastReceiver {
 public void onReceive(Context c,Intent i){if(Intent.ACTION_BOOT_COMPLETED.equals(i.getAction()))RuleAccess.refresh(c);}
}
