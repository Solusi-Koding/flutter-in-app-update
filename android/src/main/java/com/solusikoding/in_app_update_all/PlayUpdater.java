package com.solusikoding.in_app_update_all;

import android.app.Activity;
import android.content.Context;
import com.google.android.play.core.appupdate.AppUpdateInfo;
import com.google.android.play.core.appupdate.AppUpdateManager;
import com.google.android.play.core.appupdate.AppUpdateManagerFactory;
import com.google.android.play.core.appupdate.AppUpdateOptions;
import com.google.android.play.core.install.InstallState;
import com.google.android.play.core.install.InstallStateUpdatedListener;
import com.google.android.play.core.install.model.AppUpdateType;
import com.google.android.play.core.install.model.InstallStatus;
import io.flutter.plugin.common.MethodChannel;
import io.flutter.plugin.common.MethodChannel.Result;
import java.util.HashMap;
import java.util.Map;

final class PlayUpdater implements InstallStateUpdatedListener {
  private final AppUpdateManager manager;
  private final MethodChannel channel;
  private boolean listening;

  PlayUpdater(Context context, MethodChannel channel) {
    this.manager = AppUpdateManagerFactory.create(context);
    this.channel = channel;
  }

  void check(Result result) {
    manager
        .getAppUpdateInfo()
        .addOnSuccessListener(
            info -> {
              if (isActive(info.installStatus())) listen();
              result.success(describe(info));
            })
        .addOnFailureListener(e -> result.error("play", e.getMessage(), null));
  }

  // AppUpdateInfo is single use, so every start asks Play for a fresh one.
  void start(Activity activity, boolean immediate, Result result) {
    if (activity == null) {
      result.error("play", "No foreground activity", null);
      return;
    }
    int type = immediate ? AppUpdateType.IMMEDIATE : AppUpdateType.FLEXIBLE;
    manager
        .getAppUpdateInfo()
        .addOnSuccessListener(
            info -> {
              if (!immediate) listen();
              manager
                  .startUpdateFlow(info, activity, AppUpdateOptions.newBuilder(type).build())
                  .addOnSuccessListener(result::success)
                  .addOnFailureListener(e -> result.error("play", e.getMessage(), null));
            })
        .addOnFailureListener(e -> result.error("play", e.getMessage(), null));
  }

  void complete(Result result) {
    manager
        .completeUpdate()
        .addOnSuccessListener(unused -> result.success(null))
        .addOnFailureListener(e -> result.error("play", e.getMessage(), null));
  }

  void dispose() {
    if (listening) manager.unregisterListener(this);
    listening = false;
  }

  private void listen() {
    if (listening) return;
    manager.registerListener(this);
    listening = true;
  }

  private static boolean isActive(int status) {
    return status == InstallStatus.PENDING
        || status == InstallStatus.DOWNLOADING
        || status == InstallStatus.INSTALLING;
  }

  @Override
  public void onStateUpdate(InstallState state) {
    Map<String, Object> event = new HashMap<>();
    event.put("installStatus", state.installStatus());
    event.put("received", state.bytesDownloaded());
    event.put("total", state.totalBytesToDownload());
    channel.invokeMethod("playState", event);
  }

  private static Map<String, Object> describe(AppUpdateInfo info) {
    Map<String, Object> map = new HashMap<>();
    map.put("availability", info.updateAvailability());
    map.put("installStatus", info.installStatus());
    map.put("versionCode", info.availableVersionCode());
    map.put("priority", info.updatePriority());
    map.put("immediateAllowed", info.isUpdateTypeAllowed(AppUpdateType.IMMEDIATE));
    map.put("flexibleAllowed", info.isUpdateTypeAllowed(AppUpdateType.FLEXIBLE));
    map.put("received", info.bytesDownloaded());
    map.put("total", info.totalBytesToDownload());
    return map;
  }
}
