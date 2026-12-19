import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:flashshare/main.dart';

void main() {
  test('parseUploadArgs collects existing files from --upload forms', () {
    final dir = Directory.systemTemp.createTempSync('flashshare_args_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final a = File('${dir.path}/a.txt')..writeAsStringSync('a');
    final b = File('${dir.path}/b space.txt')..writeAsStringSync('b');
    final c = File('${dir.path}/c.txt')..writeAsStringSync('c');
    final missing = '${dir.path}/missing.txt';

    final paths = parseUploadArgs([
      '--unrelated',
      '--upload',
      a.path,
      '--upload=${b.path}',
      '--other',
      c.path,
      missing,
    ]);

    expect(paths, [a.path, b.path]);
  });

  test('parseUploadArgs supports multiple paths after one --upload flag', () {
    final dir = Directory.systemTemp.createTempSync('flashshare_args_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final a = File('${dir.path}/one.bin')..writeAsStringSync('1');
    final b = File('${dir.path}/two.bin')..writeAsStringSync('2');

    expect(parseUploadArgs(['--upload', a.path, b.path]), [a.path, b.path]);
    expect(parseUploadArgs(const []), isEmpty);
    expect(parseUploadArgs(['--upload']), isEmpty);
  });
}
