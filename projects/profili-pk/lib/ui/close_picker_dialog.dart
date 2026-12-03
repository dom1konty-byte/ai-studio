import 'package:material_ui/material_ui.dart';

import '../platform/apis.dart';
import '../platform/proc_match.dart';
import '../state/app_controller.dart';
import 'app_picker_dialog.dart';

/// Окно «Выбери, что закрывать»: общий [AppPickerDialog] в режиме «закрывать».
Future<List<ProcInfo>?> showClosePicker(BuildContext context, AppController c) async {
  final r = await showAppPicker(context, c, mode: PickMode.close);
  if (r == null) return null;
  return [for (final a in r.apps) ProcInfo(pid: 0, name: baseName(a.path), path: a.path)];
}
