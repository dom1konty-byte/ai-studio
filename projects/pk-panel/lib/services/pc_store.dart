import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../models/pc.dart';

abstract class PcStore {
  Future<PairedPc?> load();
  Future<void> save(PairedPc pc);
  Future<void> clear();
}

/// Токен и отпечаток сертификата лежат в защищённом хранилище Android.
class SecurePcStore implements PcStore {
  SecurePcStore([FlutterSecureStorage? storage])
    : _s = storage ?? const FlutterSecureStorage();

  static const _key = 'pc';
  final FlutterSecureStorage _s;

  @override
  Future<PairedPc?> load() async {
    final raw = await _s.read(key: _key);
    if (raw == null) return null;
    try {
      return PairedPc.fromJson(jsonDecode(raw));
    } on FormatException {
      return null;
    }
  }

  @override
  Future<void> save(PairedPc pc) =>
      _s.write(key: _key, value: jsonEncode(pc.toJson()));

  @override
  Future<void> clear() => _s.delete(key: _key);
}

class MemoryPcStore implements PcStore {
  MemoryPcStore([this.pc]);
  PairedPc? pc;

  @override
  Future<PairedPc?> load() async => pc;

  @override
  Future<void> save(PairedPc value) async => pc = value;

  @override
  Future<void> clear() async => pc = null;
}
