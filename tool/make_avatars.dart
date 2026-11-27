import 'dart:io';

import 'package:image/image.dart' as img;

void main() {
  const src = r'D:\Mis Proyectos\Go + Wails v3\Avatars';
  const dst = r'D:\Mis Proyectos\Go + Wails v3\ELA Group\assets\avatars';

  final outDir = Directory(dst);
  if (!outDir.existsSync()) outDir.createSync(recursive: true);

  final files = <File>[];
  for (final e in Directory(src).listSync()) {
    if (e is File && RegExp(r'\.(jpe?g|png)$', caseSensitive: false).hasMatch(e.path)) {
      files.add(e);
    }
  }
  final newFolder = Directory('$src\\New folder');
  if (newFolder.existsSync()) {
    for (final e in newFolder.listSync()) {
      if (e is File && RegExp(r'\.jpe?g$', caseSensitive: false).hasMatch(e.path)) {
        files.add(e);
      }
    }
  }

  files.sort((a, b) => a.path.toLowerCase().compareTo(b.path.toLowerCase()));

  final map = <String>[];
  var i = 0;
  for (final f in files) {
    i++;
    final name = 'avatar_${i.toString().padLeft(2, '0')}.jpg';
    final im = img.decodeImage(f.readAsBytesSync());
    if (im == null) {
      stderr.writeln('SKIP ${f.path}');
      continue;
    }
    final side = im.width < im.height ? im.width : im.height;
    final x = (im.width - side) ~/ 2;
    final y = (im.height - side) ~/ 2;
    final square = img.copyCrop(im, x: x, y: y, width: side, height: side);
    final resized = img.copyResize(square, width: 256, height: 256,
        interpolation: img.Interpolation.average);
    File('$dst\\$name').writeAsBytesSync(img.encodeJpg(resized, quality: 88));
    map.add('$name <- ${f.uri.pathSegments.last}');
    stdout.writeln('$name <- ${f.uri.pathSegments.last}');
  }

  File('$dst\\MAP.txt').writeAsStringSync(map.join('\n'));
  stdout.writeln('total: ${map.length}');
}
