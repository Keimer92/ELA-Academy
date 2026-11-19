import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

class CertificateStudent {
  final String name;
  final double? grade;
  final String level;
  final String? teacherName;

  CertificateStudent({
    required this.name,
    this.grade,
    required this.level,
    this.teacherName,
  });
}

String formatGrade(double? grade) {
  if (grade == null) return '\u2014';
  if (grade >= 90) return '${grade.toInt()}%, Excellent.';
  return '${grade.toInt()}%, Very Good.';
}

String formatLevel(String level) {
  final match = RegExp(r'(\d+)').firstMatch(level.toLowerCase().trim());
  if (match != null) {
    final num = int.parse(match.group(1)!);
    const ordinals = {
      1: 'FIRST', 2: 'SECOND', 3: 'THIRD', 4: 'FOURTH',
      5: 'FIFTH', 6: 'SIXTH', 7: 'SEVENTH', 8: 'EIGHT',
      9: 'NINTH', 10: 'TENTH', 11: 'ELEVENTH', 12: 'TWELFTH',
    };
    if (ordinals.containsKey(num)) return ordinals[num]!;
  }
  return level.toUpperCase();
}

String formatDate(String dateStr) {
  if (dateStr.isEmpty) return '';
  final parts = dateStr.split('-');
  if (parts.length != 3) return dateStr;
  final year = int.parse(parts[0]);
  final month = int.parse(parts[1]);
  final day = int.parse(parts[2]);
  final date = DateTime(year, month, day);

  const weekdays = ['Sunday', 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday'];
  const months = [
    'January', 'February', 'March', 'April', 'May', 'June',
    'July', 'August', 'September', 'October', 'November', 'December',
  ];

  final dayOfWeek = weekdays[date.weekday % 7];
  final monthName = months[date.month - 1];

  String suffix = 'th';
  if (day % 10 == 1 && day != 11) { suffix = 'st'; }
  else if (day % 10 == 2 && day != 12) { suffix = 'nd'; }
  else if (day % 10 == 3 && day != 13) { suffix = 'rd'; }

  return '$dayOfWeek, $monthName $day$suffix, $year.';
}

String _escapeXml(String s) {
  return s
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;')
      .replaceAll("'", '&apos;');
}

String _applyCasing(String text, String placeholder) {
  final inner = placeholder.replaceAll(RegExp(r'[()\[\]{}]'), '');
  if (inner == inner.toUpperCase()) return text.toUpperCase();
  if (inner == inner.toLowerCase()) return text.toLowerCase();
  if (inner.isNotEmpty && inner[0] == inner[0].toUpperCase()) {
    return text.replaceAllMapped(
      RegExp(r'[\p{L}\p{N}]+', unicode: true),
      (m) => m.group(0)!.substring(0, 1).toUpperCase() + m.group(0)!.substring(1).toLowerCase(),
    );
  }
  return text;
}

String _replacePlaceholders(
  String content,
  CertificateStudent student,
  String teacherName,
  String deliveryDate,
) {
  final paragraphRegex =
      RegExp(r'<a:p(?:\s[^>]*)?>[\s\S]*?</a:p>', caseSensitive: false);
  final tRegex =
      RegExp(r'<a:t(?:\s[^>]*)?>([\s\S]*?)</a:t>', caseSensitive: false);
  final phRegex = RegExp(
    r'\[\[(nombre|nota|nivel|profesor|fecha)\]\]|'
    r'\(\((nombre|nota|nivel|profesor|fecha)\)\)',
    caseSensitive: false,
  );

  return content.replaceAllMapped(paragraphRegex, (pm) {
    final para = pm.group(0)!;
    final tMatches = tRegex.allMatches(para).toList();
    if (tMatches.isEmpty) return para;

    final runStarts = <int>[];
    final runTexts = <String>[];
    final full = StringBuffer();
    for (final m in tMatches) {
      runStarts.add(full.length);
      final t = m.group(1)!;
      runTexts.add(t);
      full.write(t);
    }
    final text = full.toString();

    final phs = phRegex.allMatches(text).toList();
    if (phs.isEmpty) return para;

    final valueAtStart = <int, String>{};
    final inside = List<bool>.filled(text.length, false);
    for (final ph in phs) {
      valueAtStart[ph.start] = _placeholderValue(ph, student, teacherName, deliveryDate);
      for (var i = ph.start; i < ph.end; i++) {
        inside[i] = true;
      }
    }

    final innerStart = <int>[];
    final innerEnd = <int>[];
    for (final m in tMatches) {
      final g = m.group(0)!;
      innerStart.add(m.start + (g.indexOf('>') + 1));
      innerEnd.add(m.end - '</a:t>'.length);
    }

    final newRuns = <String>[];
    for (var r = 0; r < tMatches.length; r++) {
      final buf = StringBuffer();
      for (var j = runStarts[r]; j < runStarts[r] + runTexts[r].length; j++) {
        final v = valueAtStart[j];
        if (v != null) {
          buf.write(v);
        } else if (!inside[j]) {
          buf.writeCharCode(text.codeUnitAt(j));
        }
      }
      newRuns.add(buf.toString());
    }

    var out = StringBuffer();
    var pos = 0;
    for (var r = 0; r < tMatches.length; r++) {
      out.write(para.substring(pos, innerStart[r]));
      out.write(newRuns[r]);
      pos = innerEnd[r];
    }
    out.write(para.substring(pos));
    return out.toString();
  });
}

String _placeholderValue(
  Match hit,
  CertificateStudent student,
  String teacherName,
  String deliveryDate,
) {
  final key = (hit.group(1) ?? hit.group(2))!.toLowerCase();
  String val;
  switch (key) {
    case 'nombre':
      val = student.name;
    case 'nota':
      val = formatGrade(student.grade);
    case 'nivel':
      val = formatLevel(student.level);
    case 'profesor':
      val = student.teacherName ?? teacherName;
    case 'fecha':
      val = formatDate(deliveryDate);
    default:
      return hit.group(0)!;
  }
  return _escapeXml(_applyCasing(val, hit.group(0)!));
}

String _healSplitPlaceholders(String xml) {
  return xml.replaceAll(
    RegExp(r'</([a-z0-9]+:)?t>\s*</([a-z0-9]+:)?r>\s*\2r>(?:\2rPr[^>]*/>|'
        r'\2rPr[\s\S]*?</\2rPr>)?\s*\1t>', caseSensitive: false),
    '',
  );
}

Future<Uint8List> _generatePerStudentCertificates(
  Uint8List templateBytes,
  List<CertificateStudent> students,
  String teacherName,
  String deliveryDate,
) async {
  final decoder = ZipDecoder();
  final archive = decoder.decodeBytes(templateBytes.buffer.asUint8List());

  final slideFiles = archive.files
      .where((f) => f.name.startsWith('ppt/slides/') && f.name.endsWith('.xml') && f.isFile)
      .toList();

  if (slideFiles.isEmpty) throw Exception('No slide XML files found in template');

  final out = Archive();
  for (final f in archive.files) {
    if (f.isFile) {
      out.addFile(ArchiveFile(f.name, f.size, f.content as List<int>));
    }
  }

  final templateSlide = slideFiles.first;
  final slidePath = templateSlide.name;
  String templateContent = utf8.decode(templateSlide.content as List<int>);
  templateContent = _healSplitPlaceholders(templateContent);

  for (int i = 0; i < students.length; i++) {
    final student = students[i];
    String slideContent = templateContent;
    slideContent = _replacePlaceholders(slideContent, student, teacherName, deliveryDate);

    final newSlidePath = slidePath.replaceAllMapped(
      RegExp(r'/slide(\d+)\.'),
      (m) => '/slide${i + 1}.',
    );
    _replaceFileInArchive(out, newSlidePath, utf8.encode(slideContent));

    final relsPath = '${slidePath.replaceFirst('ppt/slides/', 'ppt/slides/_rels/')}.rels';
    final relsFile = archive.files.where((f) => f.name == relsPath).firstOrNull;
    if (relsFile != null) {
      final newRelsPath = relsPath.replaceAllMapped(
        RegExp(r'/slide(\d+)\.'),
        (m) => '/slide${i + 1}.',
      );
      _replaceFileInArchive(out, newRelsPath, relsFile.content as List<int>);
    }
  }

  for (final f in archive.files) {
    if (!f.isFile) continue;

    final isSlideFile = slideFiles.any((sf) => sf.name == f.name);
    final isSlideRels = f.name.startsWith('ppt/slides/_rels/slide');
    if (isSlideFile || isSlideRels) continue;

    List<int> content = f.content as List<int>;
    final name = f.name;

    if (name == 'ppt/presentation.xml') {
      String text = utf8.decode(content);
      final sldIdRegex = RegExp(r'<(p:)?sldIdLst>[\s\S]*?</\1?sldIdLst>', caseSensitive: false);
      final match = sldIdRegex.firstMatch(text);
      if (match != null) {
        final prefix = match.group(1) ?? '';
        String sldIds = '<${prefix}sldIdLst>';
        for (int i = 1; i <= students.length; i++) {
          sldIds += '<${prefix}sldId id="${256 + i}" r:id="rIdSld$i"/>';
        }
        sldIds += '</${prefix}sldIdLst>';
        text = text.replaceFirst(sldIdRegex, sldIds);
      }
      _replaceFileInArchive(out, name, utf8.encode(text));
    } else if (name == 'ppt/_rels/presentation.xml.rels') {
      String text = utf8.decode(content);
      final relRegex = RegExp(
        r'<Relationship\s+[^>]*?Type="[^"]*relationships/slide"[^>]*?Target="(?:/ppt/)?slides/slide1\.xml"[^>]*?/>',
        caseSensitive: false,
      );
      String slideRels = '';
      for (int i = 1; i <= students.length; i++) {
        slideRels += '<Relationship Id="rIdSld$i" '
            'Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/slide" '
            'Target="slides/slide$i.xml"/>';
      }
      text = text.replaceFirst(relRegex, slideRels);
      _replaceFileInArchive(out, name, utf8.encode(text));
    } else if (name == '[Content_Types].xml') {
      String text = utf8.decode(content);
      final overrideRegex = RegExp(
        r'<Override\s+[^>]*?PartName="(?:/ppt)?/slides/slide1\.xml"[^>]*?/>',
        caseSensitive: false,
      );
      String overrides = '';
      for (int i = 1; i <= students.length; i++) {
        overrides += '<Override PartName="/ppt/slides/slide$i.xml" '
            'ContentType="application/vnd.openxmlformats-officedocument.presentationml.slide+xml"/>';
      }
      text = text.replaceFirst(overrideRegex, overrides);
      _replaceFileInArchive(out, name, utf8.encode(text));
    } else {
      _replaceFileInArchive(out, name, content);
    }
  }

  final encoder = ZipEncoder();
  final encoded = encoder.encode(out);
  if (encoded == null) throw Exception('Failed to encode archive');
  return Uint8List.fromList(encoded);
}

void _replaceFileInArchive(Archive archive, String name, List<int> content) {
  archive.addFile(ArchiveFile(name, content.length, content));
}

Future<void> _convertWithPowerShell(
  String inputPath,
  String outputPath,
  String format,
) async {
  final script = r'''
param([string]$InputPath, [string]$OutputPath, [string]$Format)
try {
    $ppt = New-Object -ComObject PowerPoint.Application
    if ($Format -eq "pdf") {
        $presentation = $ppt.Presentations.Open($InputPath, $true, $false, $false)
        $presentation.SaveAs($OutputPath, 32)
        $presentation.Close()
    } elseif ($Format -eq "png") {
        $presentation = $ppt.Presentations.Open($InputPath, $false, $false, $true)
        if ($ppt.Windows.Count -gt 0) {
            $ppt.Windows.Item(1).WindowState = 2
        }
        foreach ($slide in $presentation.Slides) {
            foreach ($shape in $slide.Shapes) {
                if ($shape.HasTextFrame) {
                    try {
                        $currentSize = $shape.TextFrame2.AutoSize
                        $shape.TextFrame2.AutoSize = 0
                        $shape.TextFrame2.AutoSize = $currentSize
                    } catch {}
                }
            }
        }
        $w = [Math]::Round($presentation.PageSetup.SlideWidth * 3)
        $h = [Math]::Round($presentation.PageSetup.SlideHeight * 3)
        $i = 1
        foreach ($slide in $presentation.Slides) {
            $slidePath = [System.IO.Path]::Combine($OutputPath, "temp_slide_$i.png")
            $slide.Export($slidePath, "PNG", $w, $h)
            $i++
        }
        $presentation.Close()
    }
} catch {
    Write-Error $_.Exception.Message
    exit 1
} finally {
    if ($ppt -ne $null) {
        if ($ppt.Presentations.Count -eq 0) {
            $ppt.Quit()
        }
        [System.Runtime.Interopservices.Marshal]::ReleaseComObject($ppt) | Out-Null
    }
}
''';

  final tmpDir = await getApplicationDocumentsDirectory();
  final scriptPath = '${tmpDir.path}/ppt_convert.ps1';
  await File(scriptPath).writeAsString(script);

  final result = await Process.run('powershell', [
    '-ExecutionPolicy', 'Bypass',
    '-File', scriptPath,
    '-InputPath', inputPath,
    '-OutputPath', outputPath,
    '-Format', format,
  ]);

  if (result.exitCode != 0) {
    throw Exception('Error convirtiendo con PowerPoint: ${result.stderr}');
  }
}

Future<Map<String, dynamic>> generateCertificates({
  required String templatePath,
  required List<CertificateStudent> students,
  required String teacherName,
  required String deliveryDate,
  String format = 'pptx',
  void Function(int current, int total, String name)? onProgress,
}) async {
  onProgress?.call(0, 1, 'Generando archivo de PowerPoint...');

  final templateBytes = await File(templatePath).readAsBytes();
  final pptx = await _generatePerStudentCertificates(
    templateBytes, students, teacherName, deliveryDate,
  );

  final templateDir = p.dirname(templatePath);
  final levelName = students.isNotEmpty ? students.first.level : 'General';
  final subFolder = '$teacherName - $levelName';
  final baseDir = '$templateDir/$subFolder';
  await Directory(baseDir).create(recursive: true);

  final safeDate = deliveryDate.replaceAll('/', '-');
  final pptxPath = '$baseDir/Todos los estudiantes $safeDate.pptx';
  await File(pptxPath).writeAsBytes(pptx);

  int errors = 0;

  if (format == 'pdf') {
    if (!Platform.isWindows) {
      throw Exception('La conversión a PDF solo está disponible en Windows (requiere PowerPoint).');
    }
    onProgress?.call(1, 1, 'Convirtiendo a PDF...');

    final pdfPath = '$baseDir/Todos los estudiantes $safeDate.pdf';

    try {
      await _convertWithPowerShell(pptxPath, pdfPath, 'pdf');
    } catch (e) {
      errors = students.length;
      throw Exception(
        'No se pudo convertir a PDF. Asegúrate de tener PowerPoint instalado.\n'
        'Error: $e',
      );
    }

    if (Platform.isWindows) {
      try {
        await Process.run('cmd', ['/c', 'start', '', pdfPath], runInShell: true);
      } catch (_) {}
    }
  } else if (format == 'png') {
    if (!Platform.isWindows) {
      throw Exception('La exportación a imágenes solo está disponible en Windows (requiere PowerPoint).');
    }
    onProgress?.call(1, 1, 'Exportando imágenes PNG...');

    final pngDir = '$baseDir/Todos los estudiantes $safeDate';
    await Directory(pngDir).create(recursive: true);

    try {
      await _convertWithPowerShell(pptxPath, pngDir, 'png');
      for (int i = 0; i < students.length; i++) {
        final safeName = students[i].name.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
        final src = '$pngDir/temp_slide_${i + 1}.png';
        final dst = '$pngDir/${i + 1}. $safeName.png';
        final srcFile = File(src);
        if (await srcFile.exists()) {
          await srcFile.rename(dst);
        } else {
          errors++;
        }
      }
    } catch (e) {
      errors = students.length;
      throw Exception(
        'No se pudieron exportar las imágenes. Asegúrate de tener PowerPoint instalado.\n'
        'Error: $e',
      );
    }

    if (Platform.isWindows) {
      try {
        await Process.run('explorer', [pngDir], runInShell: true);
      } catch (_) {}
    }
  } else if (Platform.isWindows) {
    try {
      await Process.run('cmd', ['/c', 'start', '', pptxPath], runInShell: true);
    } catch (_) {}
  }

  return {'success': 1, 'errors': errors};
}
