package com.solusikoding.in_app_update_all;

import android.content.ActivityNotFoundException;
import android.content.Context;
import android.content.Intent;
import android.content.pm.PackageInfo;
import android.content.pm.PackageManager;
import android.content.pm.Signature;
import android.content.pm.SigningInfo;
import android.net.Uri;
import android.os.Build;
import android.os.StatFs;
import android.provider.Settings;
import androidx.core.content.FileProvider;
import androidx.core.content.pm.PackageInfoCompat;
import java.io.File;
import java.io.IOException;
import java.util.Arrays;
import java.util.Collections;
import java.util.HashSet;
import java.util.Set;

final class ApkInstaller {
  private static final String DIRECTORY = "in_app_update_all";
  private static final String APK_MIME = "application/vnd.android.package-archive";

  private final Context context;

  ApkInstaller(Context context) {
    this.context = context;
  }

  private String authority() {
    return context.getPackageName() + ".in_app_update_all.provider";
  }

  boolean isSupported() {
    return context.getPackageManager().resolveContentProvider(authority(), 0) != null;
  }

  // Cache storage on purpose: files here are excluded from Android auto backup,
  // where a single APK would blow the 25 MB quota and disable the app's backups.
  File directory() {
    File dir = new File(context.getCacheDir(), DIRECTORY);
    //noinspection ResultOfMethodCallIgnored
    dir.mkdirs();
    return dir;
  }

  long freeBytes() {
    try {
      return new StatFs(directory().getAbsolutePath()).getAvailableBytes();
    } catch (RuntimeException e) {
      return -1;
    }
  }

  boolean canInstall() {
    return Build.VERSION.SDK_INT < Build.VERSION_CODES.O
        || context.getPackageManager().canRequestPackageInstalls();
  }

  boolean openSettings() {
    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return true;
    Uri self = Uri.parse("package:" + context.getPackageName());
    return start(new Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, self))
        || start(new Intent(Settings.ACTION_SECURITY_SETTINGS));
  }

  private boolean start(Intent intent) {
    try {
      context.startActivity(intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK));
      return true;
    } catch (ActivityNotFoundException | SecurityException e) {
      return false;
    }
  }

  /** Returns null when the APK can replace the running app, otherwise an error code. */
  String validate(String path) {
    File file = resolve(path);
    if (file == null) return "fileMissing";

    PackageManager pm = context.getPackageManager();
    PackageInfo archive = pm.getPackageArchiveInfo(file.getPath(), signatureFlag());
    if (archive == null) {
      // Null also covers APKs the platform refuses to parse, such as a higher minSdk.
      return "invalidFile";
    }
    if (!context.getPackageName().equals(archive.packageName)) return "packageMismatch";
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N
        && archive.applicationInfo != null
        && archive.applicationInfo.minSdkVersion > Build.VERSION.SDK_INT) {
      return "incompatible";
    }

    PackageInfo installed;
    try {
      installed = pm.getPackageInfo(context.getPackageName(), signatureFlag());
    } catch (PackageManager.NameNotFoundException e) {
      return "invalidFile";
    }
    if (PackageInfoCompat.getLongVersionCode(archive)
        < PackageInfoCompat.getLongVersionCode(installed)) {
      return "downgrade";
    }

    Set<Signature> current = signatures(installed, false);
    Set<Signature> candidate = signatures(archive, true);
    // Some Android releases return no signatures for archives. The system installer
    // still enforces the match, so only a proven mismatch is reported here.
    if (!current.isEmpty()
        && !candidate.isEmpty()
        && Collections.disjoint(current, candidate)) {
      return "signatureMismatch";
    }
    return null;
  }

  /** Opens the system installer. Returns null on success, otherwise an error code. */
  String install(String path) {
    if (!isSupported()) return "notConfigured";
    if (!canInstall()) return "permissionRequired";
    String invalid = validate(path);
    if (invalid != null) return invalid;
    try {
      Uri uri = FileProvider.getUriForFile(context, authority(), new File(path).getCanonicalFile());
      Intent intent =
          new Intent(Intent.ACTION_VIEW)
              .setDataAndType(uri, APK_MIME)
              .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);
      return start(intent) ? null : "installerUnavailable";
    } catch (IOException | IllegalArgumentException e) {
      return "installerUnavailable";
    }
  }

  private File resolve(String path) {
    if (path == null) return null;
    try {
      File file = new File(path).getCanonicalFile();
      String base = directory().getCanonicalPath() + File.separator;
      return file.getPath().startsWith(base) && file.isFile() ? file : null;
    } catch (IOException e) {
      return null;
    }
  }

  @SuppressWarnings("deprecation")
  private static int signatureFlag() {
    return Build.VERSION.SDK_INT >= Build.VERSION_CODES.P
        ? PackageManager.GET_SIGNING_CERTIFICATES
        : PackageManager.GET_SIGNATURES;
  }

  // History is included for the archive so an update signed with a rotated key passes.
  @SuppressWarnings("deprecation")
  private static Set<Signature> signatures(PackageInfo info, boolean history) {
    Signature[] found;
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
      SigningInfo signing = info.signingInfo;
      if (signing == null) return Collections.emptySet();
      found =
          history && !signing.hasMultipleSigners()
              ? signing.getSigningCertificateHistory()
              : signing.getApkContentsSigners();
    } else {
      found = info.signatures;
    }
    return found == null ? Collections.emptySet() : new HashSet<>(Arrays.asList(found));
  }
}
