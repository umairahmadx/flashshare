import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flashshare/api/api_config.dart';
import 'package:flashshare/models.dart';

abstract class StorageClient {
  Future<UploadInit> uploadInit(String filename, String contentType, int size);
  Future<Map<int, String>> uploadParts(
      String uploadId, List<int> partNumbers, String ownerToken);
  Future<void> uploadCompleteMultipart(
      String uploadId, List<PartEtag> parts, String ownerToken);
  Future<void> uploadAbort(String uploadId, String ownerToken);
  Future<FileRecord> uploadConfirm({
    required String filename,
    required int size,
    required String contentType,
    required String r2Key,
    String? collectionId,
  });
  Future<Collection> createCollection({int? expectedFileCount});
  Future<void> deleteFile(String id, String ownerToken);
  Future<void> deleteCollection(String id, String ownerToken);

  // Owner-only share settings. Same shape for files and collections.
  Future<void> setPassword(
      String kind, String id, String password, String ownerToken);
  Future<void> removePassword(String kind, String id, String ownerToken);
  Future<void> setExpiry(String kind, String id, int? days, String ownerToken);
  Future<void> setMaxDownloads(
      String kind, String id, int? maxDownloads, String ownerToken);
  Future<void> uploadThumbnail(
      String id, Uint8List bytes, String ownerToken);
  Future<Map<String, dynamic>> bandwidthStatus();
}

class HttpStorageClient implements StorageClient {
  final Dio _dio;
  final String baseUrl;
  String visitorToken;

  HttpStorageClient(this._dio, this.visitorToken, {String? baseUrl})
      : baseUrl = normalizeBaseUrl(baseUrl ?? defaultApiBaseUrl()) {
    _dio.options.baseUrl = this.baseUrl;
    _dio.options.validateStatus = (_) => true;
  }

  /// Header values derived from credentials must not contain CR/LF, otherwise
  /// a tampered preferences file could try to inject another HTTP header.
  static String _safeHeaderValue(String value, String name) {
    if (value.isEmpty || value.contains('\r') || value.contains('\n')) {
      throw ArgumentError('Invalid $name');
    }
    return value;
  }

  Map<String, String> get _visitorHeaders => {
        'X-Visitor-Token':
            _safeHeaderValue(visitorToken, 'visitor token'),
        'Content-Type': 'application/json',
      };

  Map<String, String> _owner(String t) => {
        'Authorization':
            'Owner ${_safeHeaderValue(t, 'owner token')}',
        'Content-Type': 'application/json',
      };

  String _segment(String value) => Uri.encodeComponent(value);

  @override
  Future<UploadInit> uploadInit(String filename, String ct, int size) async {
    final r = await _dio.post('/upload/init',
        options: Options(headers: _visitorHeaders),
        data: {'filename': filename, 'content_type': ct, 'size': size});
    _assertOk(r);
    return UploadInit.fromJson(_asMap(r.data));
  }

  @override
  Future<Map<int, String>> uploadParts(
      String uploadId, List<int> partNumbers, String ownerToken) async {
    final r = await _dio.post('/upload/parts',
        options: Options(headers: _owner(ownerToken)),
        data: {'upload_id': uploadId, 'part_numbers': partNumbers});
    _assertOk(r);
    // Live response: {"success": true, "urls": {"3": "https://..."}}
    final urls = _asMap(r.data)['urls'];
    if (urls is! Map) {
      throw StorageException('Malformed /upload/parts response', r.statusCode);
    }
    return {
      for (var e in urls.entries)
        if (int.tryParse('${e.key}') != null && e.value is String)
          int.parse('${e.key}'): e.value as String
    };
  }

  @override
  Future<void> uploadCompleteMultipart(
      String uploadId, List<PartEtag> parts, String ownerToken) async {
    final r = await _dio.post('/upload/complete-multipart',
        options: Options(headers: _owner(ownerToken)),
        data: {
          'upload_id': uploadId,
          'parts': parts
              .map((p) => {'partNumber': p.partNumber, 'etag': p.etag})
              .toList()
        });
    _assertOk(r);
  }

  @override
  Future<void> uploadAbort(String uploadId, String ownerToken) async {
    final r = await _dio.post('/upload/abort',
        options: Options(headers: _owner(ownerToken)),
        data: {'upload_id': uploadId});
    _assertOk(r);
  }

  @override
  Future<FileRecord> uploadConfirm({
    required String filename,
    required int size,
    required String contentType,
    required String r2Key,
    String? collectionId,
  }) async {
    final body = <String, Object>{
      'filename': filename,
      'size': size,
      'content_type': contentType,
      'r2_key': r2Key,
    };
    if (collectionId != null) body['collection_id'] = collectionId;
    final r = await _dio.post('/upload/confirm',
        options: Options(headers: _visitorHeaders), data: body);
    _assertOk(r);
    final data = _asMap(r.data);
    final file = data['file'];
    final owner = data['owner_token'];
    if (file is! Map || owner is! String) {
      throw StorageException('Malformed /upload/confirm response', r.statusCode);
    }
    return FileRecord.fromJson(
        Map<String, dynamic>.from(file), owner);
  }

  @override
  Future<Collection> createCollection({int? expectedFileCount}) async {
    final data = <String, Object>{};
    if (expectedFileCount != null) {
      data['expected_file_count'] = expectedFileCount;
    }
    final r = await _dio.post('/collection',
        options: Options(headers: _visitorHeaders), data: data);
    _assertOk(r);
    final body = _asMap(r.data);
    final collection = body['collection'];
    final owner = body['owner_token'];
    if (collection is! Map || owner is! String) {
      throw StorageException('Malformed /collection response', r.statusCode);
    }
    return Collection.fromJson(
        Map<String, dynamic>.from(collection), owner);
  }

  @override
  Future<void> deleteFile(String id, String ownerToken) async {
    final r = await _dio.delete('/file/${_segment(id)}',
        options: Options(headers: _owner(ownerToken)));
    _assertOk(r);
  }

  @override
  Future<void> deleteCollection(String id, String ownerToken) async {
    final r = await _dio.delete('/collection/${_segment(id)}',
        options: Options(headers: _owner(ownerToken)));
    _assertOk(r);
  }

  // 'file' or 'collection' — the settings endpoints mirror each other exactly,
  // so one private helper serves both.
  String _path(String kind, String id) {
    if (kind != 'file' && kind != 'collection') {
      throw ArgumentError.value(kind, 'kind');
    }
    return '/$kind/${_segment(id)}';
  }

  @override
  Future<void> setPassword(
      String kind, String id, String password, String ownerToken) async {
    final r = await _dio.post('${_path(kind, id)}/password',
        options: Options(headers: _owner(ownerToken)),
        data: {'password': password});
    _assertOk(r);
  }

  @override
  Future<void> removePassword(String kind, String id, String ownerToken) async {
    final r = await _dio.delete('${_path(kind, id)}/password',
        options: Options(headers: _owner(ownerToken)));
    _assertOk(r);
  }

  @override
  Future<void> setExpiry(
      String kind, String id, int? days, String ownerToken) async {
    final r = await _dio.post('${_path(kind, id)}/expiry',
        options: Options(headers: _owner(ownerToken)),
        data: days == null ? {} : {'days': days});
    _assertOk(r);
  }

  @override
  Future<void> setMaxDownloads(
      String kind, String id, int? maxDownloads, String ownerToken) async {
    final r = await _dio.post('${_path(kind, id)}/max-downloads',
        options: Options(headers: _owner(ownerToken)),
        data: maxDownloads == null
            ? {}
            : {'max_downloads': maxDownloads});
    _assertOk(r);
  }

  @override
  Future<void> uploadThumbnail(
      String id, Uint8List bytes, String ownerToken) async {
    final r = await _dio.post('/file/${_segment(id)}/thumbnail',
        options: Options(
          headers: {
            'Authorization':
                'Owner ${_safeHeaderValue(ownerToken, 'owner token')}',
          },
          contentType: 'image/jpeg',
        ),
        data: FormData.fromMap({
          'thumbnail': MultipartFile.fromBytes(bytes, filename: 'thumb.jpg'),
        }));
    _assertOk(r);
  }

  @override
  Future<Map<String, dynamic>> bandwidthStatus() async {
    final r = await _dio.get('/bandwidth/status',
        options: Options(headers: _visitorHeaders));
    _assertOk(r);
    return Map<String, dynamic>.from(_asMap(r.data));
  }

  static Map<String, dynamic> _asMap(Object? data) {
    if (data is Map) return Map<String, dynamic>.from(data);
    throw StorageException('Unexpected non-JSON response from server');
  }

  void _assertOk(Response r) {
    final data = r.data;
    if (data is Map && data['success'] == false) {
      throw StorageException(_errorMessage(data['error'], r.statusCode),
          r.statusCode);
    }
    if (r.statusCode != null && r.statusCode! >= 400) {
      final detail = data is Map ? _errorMessage(data['error'], r.statusCode) : null;
      throw StorageException(detail ?? 'HTTP ${r.statusCode}', r.statusCode);
    }
  }

  /// storage.to may return `"error": "message"` or
  /// `"error": {"code": "...", "message": "..."}`. Prefer the readable message.
  static String _errorMessage(Object? error, int? statusCode) {
    if (error is Map) {
      final message = error['message'] ?? error['code'];
      if (message != null && message.toString().isNotEmpty) {
        return message.toString();
      }
    } else if (error != null && error.toString().isNotEmpty) {
      return error.toString();
    }
    return 'Request failed (${statusCode ?? 'network'})';
  }
}

class StorageException implements Exception {
  final String message;
  final int? statusCode;
  StorageException(this.message, [this.statusCode]);
  @override
  String toString() =>
      statusCode == null ? message : 'StorageException($statusCode): $message';
}
