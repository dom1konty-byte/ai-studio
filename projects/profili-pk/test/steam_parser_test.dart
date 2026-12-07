import 'package:flutter_test/flutter_test.dart';
import 'package:profili_pk/platform/steam_parser.dart';

const _libNew = '''
"libraryfolders"
{
	"0"
	{
		"path"		"C:\\\\Program Files (x86)\\\\Steam"
		"apps"
		{
			"730"		"1234"
		}
	}
	"1"
	{
		"path"		"D:\\\\Games\\\\SteamLibrary"
	}
}
''';

const _libOld = '''
"LibraryFolders"
{
	"TimeNextStatsReport"		"123"
	"1"		"E:\\\\Lib"
}
''';

String _acf(String dir) => '''
"AppState"
{
	"appid"		"730"
	"installdir"		"$dir"
	"name"		"Test"
}
''';

void main() {
  test('libraryfolders: новый и старый формат', () {
    expect(parseLibraryFolders(_libNew), [r'C:\Program Files (x86)\Steam', r'D:\Games\SteamLibrary']);
    expect(parseLibraryFolders(_libOld), [r'E:\Lib']);
  });

  test('installdir из acf', () {
    expect(parseInstallDir(_acf('Counter-Strike')), 'Counter-Strike');
    expect(parseInstallDir('мусор'), isNull);
  });

  String? find(String id, Map<String, String> files, Set<String> dirs, {String steam = r'C:\Steam'}) =>
      findSteamGameFolder(
        appId: id,
        steamPath: steam,
        readFile: (p) => files[p],
        dirExists: dirs.contains,
      );

  test('папка игры находится в другой библиотеке', () {
    final files = {
      r'C:\Steam\steamapps\libraryfolders.vdf': _libNew.replaceAll(r'C:\\Program Files (x86)\\Steam', r'C:\\Steam'),
      r'D:\Games\SteamLibrary\steamapps\appmanifest_730.acf': _acf('CS'),
    };
    final dirs = {r'D:\Games\SteamLibrary\steamapps\common\CS'};
    expect(find('730', files, dirs), r'D:\Games\SteamLibrary\steamapps\common\CS');
  });

  test('недоверенные данные отбрасываются', () {
    final lib = {r'C:\Steam\steamapps\libraryfolders.vdf': _libOld};
    // installdir с .. и разделителями
    for (final bad in [r'..\..\Windows', 'a/b', '..', r'C:\x']) {
      final files = {...lib, r'C:\Steam\steamapps\appmanifest_730.acf': _acf(bad.replaceAll(r'\', r'\\'))};
      expect(find('730', files, {r'C:\Steam\steamapps\common\CS'}), isNull, reason: bad);
    }
    // не appid
    expect(find(r'730\..', {}, {}), isNull);
    // папки нет на диске
    final files = {r'C:\Steam\steamapps\appmanifest_730.acf': _acf('CS')};
    expect(find('730', files, {}), isNull);
    // путь Steam с ..
    expect(find('730', files, {r'C:\Steam\steamapps\common\CS'}, steam: r'C:\a\..\Steam'), isNull);
  });
}
