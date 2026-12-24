package com.solusikoding.in_app_update_all;

import android.app.Activity;
import android.content.ActivityNotFoundException;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.content.pm.PackageInfo;
import android.content.pm.PackageManager;
import android.net.Uri;
import android.os.Build;
import android.os.Handler;
import android.os.Looper;
import androidx.annotation.NonNull;
import androidx.core.content.pm.PackageInfoCompat;
import io.flutter.embedding.engine.plugins.FlutterPlugin;
import io.flutter.embedding.engine.plugins.activity.ActivityAware;
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding;
import io.flutter.plugin.common.MethodCall;
import io.flutter.plugin.common.MethodChannel;
import io.flutter.plugin.common.MethodChannel.MethodCallHandler;
import io.flutter.plugin.common.MethodChannel.Result;
import java.util.Arrays;
import java.util.HashMap;
import java.util.Map;
import java.util.concurrent.Callable;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

public class InAppUpdateAllPlugin implements FlutterPlugin, ActivityAware, MethodCallHandler {
  private final Handler main = new Handler(Looper.getMainLooper());
  private Context context;
  private MethodChannel channel;
  private ExecutorService worker;
  private ApkInstaller installer;
  private PlayUpdater play;
  private Activity activity;

  @Override
  public void onAttachedToEngine(@NonNull FlutterPluginBinding binding) {
    context = binding.getApplicationContext();
    channel = new MethodChannel(binding.getBinaryMessenger(), "in_app_update_all");
    channel.setMethodCallHandler(this);
    installer = new ApkInstaller(context);
    worker = Executors.newSingleThreadExecutor();
  }

  @Override
  public void onDetachedFromEngine(@NonNull FlutterPluginBinding binding) {
    channel.setMethodCallHandler(null);
    worker.shutdown();
    if (play != null) play.dispose();
    play = null;
  }

  @Override
  public void onMethodCall(@NonNull MethodCall call, @NonNull Result result) {
    switch (call.method) {
      case "info":
        async(result, this::info);
        break;
      case "getPref":
        result.success(prefs().getString(call.argument("key"), null));
        break;
      case "setPref":
        prefs().edit().putString(call.argument("key"), call.argument("value")).apply();
        result.success(null);
        break;
      case "directory":
        async(result, () -> installer.directory().getAbsolutePath());
        break;
      case "freeBytes":
        async(result, installer::freeBytes);
        break;
      case "canInstall":
        result.success(installer.canInstall());
        break;
      case "openInstallSettings":
        result.success(installer.openSettings());
        break;
      case "validateApk":
        {
          String path = call.argument("path");
          async(result, () -> installer.validate(path));
          break;
        }
      case "installApk":
        {
          String path = call.argument("path");
          async(result, () -> installer.install(path));
          break;
        }
      case "playCheck":
        play().check(result);
        break;
      case "playStart":
        play().start(activity, Boolean.TRUE.equals(call.argument("immediate")), result);
        break;
      case "playComplete":
        play().complete(result);
        break;
      case "openUrl":
        result.success(open(call.argument("url")));
        break;
      default:
        result.notImplemented();
    }
  }

  private PlayUpdater play() {
    if (play == null) play = new PlayUpdater(context, channel);
    return play;
  }

  private SharedPreferences prefs() {
    return context.getSharedPreferences("in_app_update_all", Context.MODE_PRIVATE);
  }

  private void async(Result result, Callable<Object> work) {
    worker.execute(
        () -> {
          try {
            Object value = work.call();
            main.post(() -> result.success(value));
          } catch (Exception e) {
            main.post(() -> result.error("native", e.toString(), null));
          }
        });
  }

  private Map<String, Object> info() throws PackageManager.NameNotFoundException {
    PackageManager pm = context.getPackageManager();
    PackageInfo self = pm.getPackageInfo(context.getPackageName(), 0);
    Map<String, Object> map = new HashMap<>();
    map.put("packageName", self.packageName);
    map.put("version", self.versionName);
    map.put("build", String.valueOf(PackageInfoCompat.getLongVersionCode(self)));
    map.put("installer", installerName(pm));
    map.put("directSupported", installer.isSupported());
    map.put("abis", Arrays.asList(Build.SUPPORTED_ABIS));
    map.put("osVersion", Build.VERSION.RELEASE);
    map.put("sdkInt", Build.VERSION.SDK_INT);
    return map;
  }

  @SuppressWarnings("deprecation")
  private String installerName(PackageManager pm) {
    try {
      return Build.VERSION.SDK_INT >= Build.VERSION_CODES.R
          ? pm.getInstallSourceInfo(context.getPackageName()).getInstallingPackageName()
          : pm.getInstallerPackageName(context.getPackageName());
    } catch (PackageManager.NameNotFoundException | IllegalArgumentException e) {
      return null;
    }
  }

  private boolean open(String url) {
    try {
      context.startActivity(
          new Intent(Intent.ACTION_VIEW, Uri.parse(url)).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK));
      return true;
    } catch (ActivityNotFoundException | SecurityException e) {
      return false;
    }
  }

  @Override
  public void onAttachedToActivity(@NonNull ActivityPluginBinding binding) {
    activity = binding.getActivity();
  }

  @Override
  public void onDetachedFromActivityForConfigChanges() {
    activity = null;
  }

  @Override
  public void onReattachedToActivityForConfigChanges(@NonNull ActivityPluginBinding binding) {
    activity = binding.getActivity();
  }

  @Override
  public void onDetachedFromActivity() {
    activity = null;
  }
}
