import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:uuid/uuid.dart';

import '../models/api_error.dart';
import '../models/profile_model.dart';

abstract interface class AvatarStorage {
  Future<void> save(String fileName, List<int> bytes);
  Future<List<int>?> read(String fileName);
  Future<void> delete(String fileName);
}

class FileAvatarStorage implements AvatarStorage {
  final String directory;

  const FileAvatarStorage(this.directory);

  File _file(String fileName) => File('$directory/$fileName');

  @override
  Future<void> save(String fileName, List<int> bytes) async {
    await Directory(directory).create(recursive: true);
    await _file(fileName).writeAsBytes(bytes, flush: true);
  }

  @override
  Future<List<int>?> read(String fileName) async {
    final file = _file(fileName);
    return await file.exists() ? file.readAsBytes() : null;
  }

  @override
  Future<void> delete(String fileName) async {
    final file = _file(fileName);
    if (await file.exists()) {
      await file.delete();
    }
  }
}

class AvatarImage {
  final List<int> bytes;
  final String contentType;

  const AvatarImage(this.bytes, this.contentType);
}

/// Validates, names and stores avatar images (MC-52, MC-66).
class AvatarService {
  static const int maxBytes = 2 * 1024 * 1024;
  static const String urlPrefix = '/avatars/';
  static const String _defaultSvg =
      '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 64 64">'
      '<rect width="64" height="64" fill="#6b5b4b"/>'
      '<circle cx="32" cy="24" r="12" fill="#e8d9c0"/>'
      '<path d="M10 60c0-14 10-22 22-22s22 8 22 22z" fill="#e8d9c0"/>'
      '</svg>';

  static final RegExp _storedName = RegExp(r'^[0-9a-f\-]{36}\.(png|jpg|webp)$');

  final AvatarStorage storage;
  final Uuid _uuid;

  AvatarService({required this.storage, Uuid? uuid})
      : _uuid = uuid ?? const Uuid();

  /// Decodes a base64 upload (with or without a data URL prefix) and checks it.
  Uint8List decode(String encoded) {
    var data = encoded.trim();
    if (data.startsWith('data:')) {
      data = data.substring(data.indexOf(',') + 1);
    }
    if (data.length > maxBytes ~/ 3 * 4 + 8) {
      throw _tooLarge();
    }
    final Uint8List bytes;
    try {
      bytes = base64Decode(data);
    } on FormatException {
      throw _badType();
    }
    if (bytes.length > maxBytes) {
      throw _tooLarge();
    }
    if (detectExtension(bytes) == null) {
      throw _badType();
    }
    return bytes;
  }

  /// Looks at the file content, never at a client supplied name.
  static String? detectExtension(List<int> bytes) {
    bool matches(int offset, List<int> signature) {
      if (bytes.length < offset + signature.length) {
        return false;
      }
      for (var i = 0; i < signature.length; i++) {
        if (bytes[offset + i] != signature[i]) {
          return false;
        }
      }
      return true;
    }

    if (matches(0, const [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])) {
      return 'png';
    }
    if (matches(0, const [0xFF, 0xD8, 0xFF])) {
      return 'jpg';
    }
    // "RIFF....WEBP"
    if (matches(0, const [0x52, 0x49, 0x46, 0x46]) &&
        matches(8, const [0x57, 0x45, 0x42, 0x50])) {
      return 'webp';
    }
    return null;
  }

  /// Stores an already decoded image under a server chosen name.
  Future<String> store(List<int> bytes) async {
    final extension = detectExtension(bytes);
    if (extension == null) {
      throw _badType();
    }
    final fileName = '${_uuid.v4()}.$extension';
    await storage.save(fileName, bytes);
    return '$urlPrefix$fileName';
  }

  Future<void> deleteByUrl(String? url) async {
    if (url == null || url == ProfileModel.defaultAvatarUrl) {
      return;
    }
    if (!url.startsWith(urlPrefix)) {
      return;
    }
    final fileName = url.substring(urlPrefix.length);
    if (_storedName.hasMatch(fileName)) {
      await storage.delete(fileName);
    }
  }

  Future<AvatarImage?> load(String fileName) async {
    if (fileName == 'default.svg') {
      return AvatarImage(utf8.encode(_defaultSvg), 'image/svg+xml');
    }
    if (!_storedName.hasMatch(fileName)) {
      return null;
    }
    final bytes = await storage.read(fileName);
    if (bytes == null) {
      return null;
    }
    final type = fileName.endsWith('.png')
        ? 'image/png'
        : fileName.endsWith('.jpg')
            ? 'image/jpeg'
            : 'image/webp';
    return AvatarImage(bytes, type);
  }

  static ApiException _tooLarge() => const ApiException(
        statusCode: 413,
        code: 'AVATAR_TOO_LARGE',
        message: 'Ảnh đại diện tối đa 2 MB.',
        details: {
          'fields': {'avatar': 'Ảnh đại diện tối đa 2 MB.'},
        },
      );

  static ApiException _badType() => const ApiException(
        statusCode: 400,
        code: 'AVATAR_BAD_TYPE',
        message: 'Chỉ nhận ảnh JPG, PNG hoặc WebP.',
        details: {
          'fields': {'avatar': 'Chỉ nhận ảnh JPG, PNG hoặc WebP.'},
        },
      );
}
