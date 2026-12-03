import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:noema/feature/config/data/google_drive/automatic_backup_scheduler.dart';
import 'package:workmanager_linux/workmanager_linux.dart';
import 'app.dart' show App;

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  if (Platform.isLinux &&
      await WorkmanagerLinux.maybeRunBackgroundTask(
        args,
        automaticBackupLinuxTaskDispatcher,
      )) {
    return;
  }
  if (Platform.isAndroid || Platform.isIOS) {
    await initializeAutomaticBackupWorkmanager();
  }

  runApp(const ProviderScope(child: App()));
  if (Platform.isLinux) {
    unawaited(
      initializeAutomaticBackupWorkmanager().catchError((
        Object error,
        StackTrace stackTrace,
      ) {
        debugPrint('Falha ao inicializar tarefas em background: $error');
        debugPrintStack(stackTrace: stackTrace);
      }),
    );
  }
}
