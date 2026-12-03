import 'package:file_selector/file_selector.dart';

import '../apis.dart';

class WinFilePicker implements FilePickerApi {
  @override
  Future<String?> pickFile({required String label, required List<String> extensions}) async {
    final f = await openFile(acceptedTypeGroups: [XTypeGroup(label: label, extensions: extensions)]);
    return f?.path;
  }
}
