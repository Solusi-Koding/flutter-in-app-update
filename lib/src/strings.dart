import 'package:flutter/widgets.dart';

import 'models.dart';

/// Texts used by the built-in UI. English and Indonesian ship with the
/// package; extend this class to add a language or change the wording.
class AppUpdateStrings {
  const AppUpdateStrings();

  /// Picks the bundled translation for the current locale.
  static AppUpdateStrings of(BuildContext context) =>
      switch (Localizations.maybeLocaleOf(context)?.languageCode) {
        'id' => const AppUpdateStringsId(),
        _ => const AppUpdateStrings(),
      };

  String get available => 'Update available';
  String get required => 'Update required';
  String get downloading => 'Downloading update';
  String get ready => 'Ready to install';
  String get permission => 'Permission needed';
  String get installing => 'Installing update';
  String get failed => 'Update failed';

  String get availableBody => 'A newer version of this app is ready for you.';
  String get requiredBody =>
      'This version is no longer supported. Update to keep using the app.';
  String get pausedBody => 'The download is paused. Resume where it stopped?';
  String get downloadingBody =>
      'You can hide this, the download keeps going while the app is open.';
  String get readyBody => 'Your data stays as it is.';
  String get permissionBody =>
      'Turn on "Allow from this source" for this app, then come back here.';
  String get installingBody => 'Follow the steps on the screen.';
  String get whatsNew => "What's new";

  String get update => 'Update';
  String get resume => 'Resume';
  String get install => 'Install';
  String get openSettings => 'Open settings';
  String get later => 'Later';
  String get pause => 'Pause';
  String get hide => 'Hide';
  String get retry => 'Try again';
  String get openBrowser => 'Open in browser';
  String get openStore => 'Open store';

  String get check => 'Check for updates';
  String get checking => 'Checking for updates…';
  String get upToDate => 'You have the latest version.';
  String get checkFailed => 'Could not check for updates.';

  String error(UpdateErrorCode code) => switch (code) {
    UpdateErrorCode.network => 'No connection. Try again when you are online.',
    UpdateErrorCode.timeout => 'The connection is too slow. Try again.',
    UpdateErrorCode.server => 'The update server has a problem. Try later.',
    UpdateErrorCode.storageFull =>
      'Not enough storage. Free up some space and try again.',
    UpdateErrorCode.invalidFile ||
    UpdateErrorCode.checksumMismatch ||
    UpdateErrorCode.fileMissing =>
      'The downloaded file is damaged. Download it again.',
    UpdateErrorCode.packageMismatch || UpdateErrorCode.signatureMismatch =>
      'This file is not an official update for this app.',
    UpdateErrorCode.downgrade =>
      'This file is older than the installed version.',
    UpdateErrorCode.incompatible =>
      'This update needs a newer Android version.',
    UpdateErrorCode.installerUnavailable => 'Could not open the installer.',
    UpdateErrorCode.play => 'Google Play could not start the update.',
    UpdateErrorCode.notConfigured ||
    UpdateErrorCode.unknown => 'Something went wrong. Try again.',
  };
}

class AppUpdateStringsId extends AppUpdateStrings {
  const AppUpdateStringsId();

  @override
  String get available => 'Pembaruan tersedia';
  @override
  String get required => 'Wajib diperbarui';
  @override
  String get downloading => 'Mengunduh pembaruan';
  @override
  String get ready => 'Siap dipasang';
  @override
  String get permission => 'Perlu izin';
  @override
  String get installing => 'Memasang pembaruan';
  @override
  String get failed => 'Pembaruan gagal';

  @override
  String get availableBody => 'Versi terbaru aplikasi ini sudah tersedia.';
  @override
  String get requiredBody =>
      'Versi ini sudah tidak didukung. Perbarui untuk lanjut memakai aplikasi.';
  @override
  String get pausedBody => 'Unduhan dijeda. Lanjutkan dari yang terakhir?';
  @override
  String get downloadingBody =>
      'Boleh disembunyikan, unduhan tetap berjalan selama aplikasi terbuka.';
  @override
  String get readyBody => 'Data Anda tetap aman.';
  @override
  String get permissionBody =>
      'Aktifkan "Izinkan dari sumber ini" untuk aplikasi ini, lalu kembali ke sini.';
  @override
  String get installingBody => 'Ikuti petunjuk di layar.';
  @override
  String get whatsNew => 'Yang baru';

  @override
  String get update => 'Perbarui';
  @override
  String get resume => 'Lanjutkan';
  @override
  String get install => 'Pasang';
  @override
  String get openSettings => 'Buka pengaturan';
  @override
  String get later => 'Nanti';
  @override
  String get pause => 'Jeda';
  @override
  String get hide => 'Sembunyikan';
  @override
  String get retry => 'Coba lagi';
  @override
  String get openBrowser => 'Buka di browser';
  @override
  String get openStore => 'Buka toko';

  @override
  String get check => 'Cek pembaruan';
  @override
  String get checking => 'Mengecek pembaruan…';
  @override
  String get upToDate => 'Aplikasi sudah versi terbaru.';
  @override
  String get checkFailed => 'Gagal mengecek pembaruan.';

  @override
  String error(UpdateErrorCode code) => switch (code) {
    UpdateErrorCode.network =>
      'Tidak ada koneksi. Coba lagi saat sudah online.',
    UpdateErrorCode.timeout => 'Koneksi terlalu lambat. Coba lagi.',
    UpdateErrorCode.server => 'Server pembaruan bermasalah. Coba lagi nanti.',
    UpdateErrorCode.storageFull =>
      'Penyimpanan penuh. Kosongkan sebagian lalu coba lagi.',
    UpdateErrorCode.invalidFile ||
    UpdateErrorCode.checksumMismatch ||
    UpdateErrorCode.fileMissing => 'File unduhan rusak. Unduh ulang.',
    UpdateErrorCode.packageMismatch || UpdateErrorCode.signatureMismatch =>
      'File ini bukan pembaruan resmi untuk aplikasi ini.',
    UpdateErrorCode.downgrade =>
      'File ini lebih lama dari versi yang terpasang.',
    UpdateErrorCode.incompatible =>
      'Pembaruan ini butuh versi Android yang lebih baru.',
    UpdateErrorCode.installerUnavailable => 'Pemasang tidak bisa dibuka.',
    UpdateErrorCode.play => 'Google Play gagal memulai pembaruan.',
    UpdateErrorCode.notConfigured ||
    UpdateErrorCode.unknown => 'Terjadi kendala. Coba lagi.',
  };
}
