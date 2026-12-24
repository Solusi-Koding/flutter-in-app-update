// material_ui needs Flutter 3.47, too new for many apps this supports.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../models.dart';
import '../strings.dart';
import '../updater.dart';
import 'app_update_dialog.dart';

/// A settings row that shows the update status and checks when tapped.
class AppUpdateTile extends StatelessWidget {
  const AppUpdateTile({
    super.key,
    required this.updater,
    this.strings,
    this.dialogBuilder,
  });

  final AppUpdater updater;
  final AppUpdateStrings? strings;
  final AppUpdateDialogBuilder? dialogBuilder;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: updater,
    builder: (context, state, _) {
      final texts = strings ?? AppUpdateStrings.of(context);
      final checking = state.status == UpdateStatus.checking;
      final progress = state.progress;
      final subtitle = switch (state.status) {
        UpdateStatus.checking => texts.checking,
        UpdateStatus.upToDate => texts.upToDate,
        UpdateStatus.downloading when progress != null =>
          '${texts.downloading} (${(progress * 100).floor()}%)',
        UpdateStatus.downloading => texts.downloading,
        UpdateStatus.ready => texts.ready,
        UpdateStatus.permissionRequired => texts.permission,
        UpdateStatus.installing => texts.installing,
        UpdateStatus.failed =>
          state.hasUpdate ? texts.failed : texts.checkFailed,
        UpdateStatus.available || UpdateStatus.paused => [
          texts.available,
          ?state.release?.version.name,
        ].join(' · '),
        UpdateStatus.idle => state.installed?.name,
      };
      return Material(
        type: MaterialType.transparency,
        child: ListTile(
          leading: Badge(
            isLabelVisible: state.hasUpdate,
            child: const Icon(Icons.system_update_outlined),
          ),
          title: Text(texts.check),
          subtitle: subtitle == null ? null : Text(subtitle),
          trailing: checking
              ? const SizedBox.square(
                  dimension: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : null,
          onTap: checking
              ? null
              : () => checkForAppUpdate(
                  context,
                  updater,
                  strings: strings,
                  builder: dialogBuilder,
                ),
        ),
      );
    },
  );
}
