import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter/services.dart';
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

Future<String?> _convertWithPowerShell(
  String inputPath,
  String outputPath,
  String format,
) async {
  final script = r'''
param([string]$InputPath, [string]$OutputPath, [string]$Format)
Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;

public static class PdfFileLocker
{
    [StructLayout(LayoutKind.Sequential)]
    private struct RM_UNIQUE_PROCESS
    {
        public int dwProcessId;
        public System.Runtime.InteropServices.ComTypes.FILETIME ProcessStartTime;
    }

    private const int CCH_RM_MAX_APP_NAME = 255;
    private const int CCH_RM_MAX_SVC_NAME = 63;

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    private struct RM_PROCESS_INFO
    {
        public RM_UNIQUE_PROCESS Process;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = CCH_RM_MAX_APP_NAME + 1)]
        public string strAppName;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = CCH_RM_MAX_SVC_NAME + 1)]
        public string strServiceShortName;
        public int ApplicationType;
        public uint AppStatus;
        public uint TSSessionId;
        [MarshalAs(UnmanagedType.Bool)]
        public bool bRestartable;
    }

    [DllImport("rstrtmgr.dll", CharSet = CharSet.Unicode)]
    private static extern int RmStartSession(out uint pSessionHandle, int dwSessionFlags, string strSessionKey);

    [DllImport("rstrtmgr.dll")]
    private static extern int RmEndSession(uint pSessionHandle);

    [DllImport("rstrtmgr.dll", CharSet = CharSet.Unicode)]
    private static extern int RmRegisterResources(uint pSessionHandle, uint nFiles, string[] rgsFilenames, uint nApplications, RM_UNIQUE_PROCESS[] rgApplications, uint nServices, string[] rgsServiceNames);

    [DllImport("rstrtmgr.dll")]
    private static extern int RmGetList(uint dwSessionHandle, out uint pnProcInfoNeeded, ref uint pnProcInfo, [In, Out] RM_PROCESS_INFO[] rgAffectedApps, out uint lpdwRebootReasons);

    public static int[] GetLockingPids(string path)
    {
        var pids = new List<int>();
        uint session;
        if (RmStartSession(out session, 0, Guid.NewGuid().ToString()) != 0) return pids.ToArray();
        try
        {
            uint needed = 0, count = 0, reasons;
            if (RmRegisterResources(session, 1, new[] { path }, 0, null, 0, null) != 0) return pids.ToArray();
            if (RmGetList(session, out needed, ref count, null, out reasons) == 234)
            {
                var infos = new RM_PROCESS_INFO[needed];
                count = needed;
                if (RmGetList(session, out needed, ref count, infos, out reasons) == 0)
                    foreach (var info in infos) pids.Add(info.Process.dwProcessId);
            }
        }
        finally { RmEndSession(session); }
        return pids.ToArray();
    }
}
'@ -ErrorAction Stop

function Close-PdfViewer([string]$path) {
    $pids = [PdfFileLocker]::GetLockingPids($path)
    foreach ($id in $pids) {
        if ($id -le 4) { continue }
        $proc = Get-Process -Id $id -ErrorAction SilentlyContinue
        if ($null -ne $proc) {
            try { [void]$proc.CloseMainWindow() } catch {}
        }
    }
    if ($pids.Count -gt 0) { Start-Sleep -Milliseconds 700 }
    $remaining = [PdfFileLocker]::GetLockingPids($path)
    foreach ($id in $remaining) {
        if ($id -le 4) { continue }
        $proc = Get-Process -Id $id -ErrorAction SilentlyContinue
        if ($null -ne $proc) {
            try { $proc.Kill() } catch {}
        }
    }
    if ($remaining.Count -gt 0) { Start-Sleep -Milliseconds 400 }
}

$ppt = $null
$presentation = $null
try {
    $ppt = New-Object -ComObject PowerPoint.Application
    if ($Format -eq "pdf") {
        $finalPath = $OutputPath
        if (Test-Path -LiteralPath $finalPath) {
            Close-PdfViewer $finalPath
            Remove-Item -LiteralPath $finalPath -Force -ErrorAction SilentlyContinue
        }
        $presentation = $ppt.Presentations.Open($InputPath, $true, $false, $false)
        $presentation.SaveAs($finalPath, 32)
        $presentation.Close()
        $presentation = $null
        Write-Output "OUTPUT_PATH=$finalPath"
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
        $presentation = $null
        Write-Output "OUTPUT_PATH=$OutputPath"
    }
} catch {
    Write-Error $_.Exception.Message
    exit 1
} finally {
    if ($presentation -ne $null) {
        try { $presentation.Close() } catch {}
    }
    if ($ppt -ne $null) {
        try {
            if ($ppt.Presentations.Count -eq 0) {
                $ppt.Quit()
            }
            [System.Runtime.Interopservices.Marshal]::ReleaseComObject($ppt) | Out-Null
        } catch {}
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

  final out = result.stdout as String? ?? '';
  final match = RegExp(r'^OUTPUT_PATH=(.+)$', multiLine: true).firstMatch(out);
  return match?.group(1)?.trim();
}

/// Convierte un PPTX a PDF con LibreOffice (Linux/macOS) y deja el resultado
/// en [outputPath].
Future<void> _convertWithLibreOffice(String inputPath, String outputPath) async {
  final outDir = await Directory.systemTemp.createTemp('ela_cert_lo_');
  final profile = await Directory.systemTemp.createTemp('ela_cert_profile_');
  try {
    final result = await Process.run('soffice', [
      '--headless',
      '--invisible',
      '--norestore',
      '-env:UserInstallation=${Uri.directory(profile.path)}',
      '--convert-to', 'pdf',
      '--outdir', outDir.path,
      inputPath,
    ]);
    if (result.exitCode != 0) {
      throw Exception('LibreOffice falló: ${result.stderr}');
    }
    final produced = File('${outDir.path}/${p.basenameWithoutExtension(inputPath)}.pdf');
    if (!await produced.exists()) {
      throw Exception('LibreOffice no generó el PDF. ¿Está instalado soffice?');
    }
    final target = File(outputPath);
    if (await target.exists()) await target.delete();
    try {
      await produced.rename(outputPath);
    } on FileSystemException {
      await produced.copy(outputPath);
    }
  } finally {
    try { await profile.delete(recursive: true); } catch (_) {}
    try { await outDir.delete(recursive: true); } catch (_) {}
  }
}

/// Abre un archivo o carpeta con la aplicación predeterminada del sistema.
/// En Android abre el documento en WPS Office (necesario para exportar a PDF/PNG).
Future<void> _openPath(String path) async {
  if (Platform.isAndroid) {
    try {
      await const MethodChannel('ela_academy/files')
          .invokeMethod('openWithWps', {'path': path});
    } on PlatformException catch (e) {
      if (e.code == 'wps_not_installed') {
        throw Exception(
          'Se requiere WPS Office instalado para exportar certificados en Android.',
        );
      }
      throw Exception(e.message ?? 'No se pudo abrir el archivo en WPS Office.');
    }
    return;
  }
  try {
    if (Platform.isWindows) {
      await Process.run('cmd', ['/c', 'start', '', path], runInShell: true);
    } else if (Platform.isMacOS) {
      await Process.run('open', [path]);
    } else if (Platform.isLinux) {
      await Process.run('xdg-open', [path]);
    }
  } catch (_) {}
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
  final outputName = 'Todos los estudiantes $safeDate';
  final isAndroid = Platform.isAndroid;
  final keepPptx = format == 'pptx' || isAndroid;

  // En PDF/PNG el PowerPoint es solo un paso intermedio: se genera en el
  // temporal para que la carpeta de salida contenga únicamente el resultado.
  final pptxPath = keepPptx
      ? '$baseDir/$outputName.pptx'
      : '${Directory.systemTemp.path}/ela_cert_${DateTime.now().microsecondsSinceEpoch}.pptx';
  await File(pptxPath).writeAsBytes(pptx);

  int errors = 0;

  try {
    if (isAndroid) {
      onProgress?.call(1, 1, 'Abriendo en WPS Office...');
      try {
        await _openPath(pptxPath);
      } catch (e) {
        errors = students.length;
        throw Exception(
          'No se pudo abrir el archivo en WPS Office. Asegúrate de tener WPS Office '
          'instalado para exportar certificados en Android.\nError: $e',
        );
      }
      return {
        'success': 1,
        'errors': 0,
        'message': format == 'pptx'
            ? 'Se abrió el PowerPoint en WPS Office.'
            : 'Se abrió el PowerPoint en WPS Office. Expórtalo a ${format.toUpperCase()} desde WPS para obtener el resultado final.',
      };
    } else if (format == 'pdf') {
      onProgress?.call(1, 1, 'Convirtiendo a PDF...');

      final pdfPath = '$baseDir/$outputName.pdf';

      String finalPdfPath = pdfPath;
      try {
        if (Platform.isWindows) {
          final converted = await _convertWithPowerShell(pptxPath, pdfPath, 'pdf');
          if (converted != null && converted.isNotEmpty) finalPdfPath = converted;
        } else {
          await _convertWithLibreOffice(pptxPath, pdfPath);
        }
      } catch (e) {
        errors = students.length;
        throw Exception(
          Platform.isWindows
              ? 'No se pudo convertir a PDF. Asegúrate de tener PowerPoint instalado '
                  'y de que el PDF no esté abierto en otro programa.\n'
                  'Error: $e'
              : 'No se pudo convertir a PDF. Asegúrate de tener LibreOffice instalado.\n'
                  'Error: $e',
        );
      }

      await _openPath(finalPdfPath);
    } else if (format == 'png') {
      onProgress?.call(1, 1, 'Exportando imágenes PNG...');

      final pngDir = '$baseDir/$outputName';
      await Directory(pngDir).create(recursive: true);

      try {
        if (Platform.isWindows) {
          await _convertWithPowerShell(pptxPath, pngDir, 'png');
        } else {
          final tmpPdf = '${Directory.systemTemp.path}/ela_cert_${DateTime.now().microsecondsSinceEpoch}.pdf';
          await _convertWithLibreOffice(pptxPath, tmpPdf);
          try {
            for (int i = 1; i <= students.length; i++) {
              final result = await Process.run('pdftoppm', [
                '-png', '-r', '216', '-f', '$i', '-l', '$i', '-singlefile',
                tmpPdf, '$pngDir/temp_slide_$i',
              ]);
              if (result.exitCode != 0) {
                throw Exception('pdftoppm falló: ${result.stderr}');
              }
            }
          } finally {
            try { await File(tmpPdf).delete(); } catch (_) {}
          }
        }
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
          Platform.isWindows
              ? 'No se pudieron exportar las imágenes. Asegúrate de tener PowerPoint instalado.\n'
                  'Error: $e'
              : 'No se pudieron exportar las imágenes. Asegúrate de tener LibreOffice '
                  'y poppler-utils (pdftoppm) instalados.\n'
                  'Error: $e',
        );
      }

      await _openPath(pngDir);
    } else {
      await _openPath(pptxPath);
    }
  } finally {
    if (!keepPptx) {
      try {
        await File(pptxPath).delete();
      } catch (_) {}
    }
  }

  return {'success': 1, 'errors': errors};
}
