/// Наушники/гарнитура по названию устройства (иначе — колонки).
bool isHeadphoneName(String name) {
  final n = name.toLowerCase();
  return n.contains('науш') || n.contains('headphone') || n.contains('headset') || n.contains('гарнитур');
}
