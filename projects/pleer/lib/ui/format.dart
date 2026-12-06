String formatDuration(Duration d) {
  final total = d.inSeconds < 0 ? 0 : d.inSeconds;
  final h = total ~/ 3600;
  final m = (total % 3600) ~/ 60;
  final s = total % 60;
  final ss = s.toString().padLeft(2, '0');
  return h > 0 ? '$h:${m.toString().padLeft(2, '0')}:$ss' : '$m:$ss';
}

/// «1 трек», «2 трека», «5 треков».
String tracksCount(int n) {
  final mod100 = n % 100;
  final mod10 = n % 10;
  final word = (mod100 >= 11 && mod100 <= 14)
      ? 'треков'
      : mod10 == 1
          ? 'трек'
          : (mod10 >= 2 && mod10 <= 4)
              ? 'трека'
              : 'треков';
  return '$n $word';
}
