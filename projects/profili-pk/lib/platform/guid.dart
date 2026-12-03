import 'dart:typed_data';

// GUID <-> 16 байт в раскладке Windows (Data1/2/3 little-endian).

Uint8List guidToBytes(String guid) {
  final h = guid.replaceAll(RegExp(r'[{}\-]'), '');
  if (h.length != 32 || !RegExp(r'^[0-9a-fA-F]{32}$').hasMatch(h)) {
    throw FormatException('Неверный GUID: $guid');
  }
  int part(int s, int n) => int.parse(h.substring(s, s + n), radix: 16);
  final b = ByteData(16);
  b.setUint32(0, part(0, 8), Endian.little);
  b.setUint16(4, part(8, 4), Endian.little);
  b.setUint16(6, part(12, 4), Endian.little);
  for (var i = 0; i < 8; i++) {
    b.setUint8(8 + i, part(16 + i * 2, 2));
  }
  return b.buffer.asUint8List();
}

String bytesToGuid(List<int> bytes) {
  final b = ByteData.sublistView(Uint8List.fromList(bytes.sublist(0, 16)));
  String hx(int v, int n) => v.toRadixString(16).padLeft(n, '0');
  final d4 = [for (var i = 8; i < 16; i++) hx(b.getUint8(i), 2)].join();
  return '${hx(b.getUint32(0, Endian.little), 8)}-${hx(b.getUint16(4, Endian.little), 4)}-'
      '${hx(b.getUint16(6, Endian.little), 4)}-${d4.substring(0, 4)}-${d4.substring(4)}';
}
