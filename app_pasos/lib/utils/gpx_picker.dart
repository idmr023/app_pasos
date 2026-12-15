import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import '../config/theme.dart';
import 'gpx.dart';

/// Abre el selector de archivos y parsea un .gpx. Devuelve null si el usuario
/// cancela o el archivo no es válido (muestra el motivo en un SnackBar).
///
/// `FileType.any`: en Android el MIME de .gpx no es estándar y el filtro por
/// extensión deja el archivo deshabilitado en muchos gestores.
Future<GpxRoute?> pickGpxRoute(BuildContext context) async {
  final picked = await pickGpxText(context);
  if (picked == null) return null;
  if (!context.mounted) return null;
  try {
    return parseGpx(picked.text, fallbackName: picked.baseName.isEmpty ? 'Ruta GPX' : picked.baseName);
  } on GpxParseException catch (e) {
    _fail(context, e.message);
  }
  return null;
}

void _fail(BuildContext context, String msg) => ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), backgroundColor: AppTheme.error),
    );

/// Archivo de actividad elegido: `.gpx` (texto) o `.fit` / `.zip` de Garmin
/// Connect (binario, se manda en base64 y lo lee el servidor).
typedef ActivityFile = ({String? gpx, String? fitBase64, String baseName, String ext, int bytes});

/// Abre el selector y acepta .gpx, .fit o el .zip que baja Garmin Connect con
/// "Exportar original". Reconoce el tipo por el contenido, no solo por el nombre.
Future<ActivityFile?> pickActivityFile(BuildContext context) async {
  final messenger = ScaffoldMessenger.of(context);
  void fail(String msg) => messenger.showSnackBar(
        SnackBar(content: Text(msg), backgroundColor: AppTheme.error),
      );
  try {
    final result = await FilePicker.pickFiles(type: FileType.any, withData: true);
    if (result == null || result.files.isEmpty) return null;
    final file = result.files.first;
    final bytes = file.bytes;
    if (bytes == null) {
      fail('No se pudo leer el archivo');
      return null;
    }
    final baseName = file.name.replaceAll(RegExp(r'\.(gpx|fit|zip)$', caseSensitive: false), '');
    final isFit = bytes.length >= 12 && String.fromCharCodes(bytes.sublist(8, 12)) == '.FIT';
    final isZip = bytes.length >= 4 && bytes[0] == 0x50 && bytes[1] == 0x4b && bytes[2] == 0x03 && bytes[3] == 0x04;
    if (isFit || isZip) {
      if (bytes.length > 10 * 1024 * 1024) {
        fail('El archivo es demasiado grande (máx. 10 MB)');
        return null;
      }
      return (gpx: null, fitBase64: base64Encode(bytes), baseName: baseName, ext: isZip ? 'zip' : 'fit', bytes: bytes.length);
    }
    if (bytes.length > 15 * 1024 * 1024) {
      fail('El .gpx es demasiado grande (máx. 15 MB)');
      return null;
    }
    final text = utf8.decode(bytes, allowMalformed: true);
    if (!text.contains('<gpx')) {
      fail('Ese archivo no es un .gpx, .fit ni un .zip de Garmin');
      return null;
    }
    return (gpx: text, fitBase64: null, baseName: baseName, ext: 'gpx', bytes: bytes.length);
  } catch (e) {
    fail('No se pudo abrir el archivo: $e');
  }
  return null;
}

/// Abre el selector y devuelve el texto del .gpx y su nombre sin extensión.
Future<({String text, String baseName})?> pickGpxText(BuildContext context) async {
  final messenger = ScaffoldMessenger.of(context);
  void fail(String msg) => messenger.showSnackBar(
        SnackBar(content: Text(msg), backgroundColor: AppTheme.error),
      );
  try {
    final result = await FilePicker.pickFiles(type: FileType.any, withData: true);
    if (result == null || result.files.isEmpty) return null;
    final file = result.files.first;
    final bytes = file.bytes;
    if (bytes == null) {
      fail('No se pudo leer el archivo');
      return null;
    }
    if (bytes.length > 25 * 1024 * 1024) {
      fail('El archivo es demasiado grande (máx. 25 MB)');
      return null;
    }
    final text = utf8.decode(bytes, allowMalformed: true);
    final baseName = file.name.replaceAll(RegExp(r'\.gpx$', caseSensitive: false), '');
    return (text: text, baseName: baseName);
  } catch (e) {
    fail('No se pudo abrir el GPX: $e');
  }
  return null;
}
