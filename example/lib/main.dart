// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:in_app_update_all/in_app_update_all.dart';

const _manifest = String.fromEnvironment(
  'MANIFEST_URL',
  defaultValue: 'http://10.0.2.2:8099/update.json',
);

final updater = AppUpdater(
  source: UpdateSource.json(_manifest),
  // Only for the local test server. Leave this out in a real app.
  allowHttp: true,
);

void main() => runApp(const ExampleApp());

class ExampleApp extends StatelessWidget {
  const ExampleApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'in_app_update_all',
    theme: ThemeData(colorSchemeSeed: Colors.teal),
    builder: (context, child) => AppUpdateGate(updater: updater, child: child!),
    home: Scaffold(
      appBar: AppBar(title: const Text('in_app_update_all')),
      body: ListView(
        children: [
          AppUpdateTile(updater: updater),
          ValueListenableBuilder(
            valueListenable: updater,
            builder: (context, state, _) => ListTile(
              title: Text('Channel: ${state.channel.name}'),
              subtitle: Text(
                'Installed: ${state.installed ?? '-'}\n'
                'Status: ${state.status.name}\n'
                'Error: ${state.error ?? '-'}',
              ),
            ),
          ),
        ],
      ),
    ),
  );
}
