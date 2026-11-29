import 'package:dio/dio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import 'api/api.dart';
import 'api/api_error.dart';
import 'api/models.dart';
import 'auth/session.dart';
import 'config.dart';

/// A file the user picked, independent of the picker plugin (so tests can fake it).
class PickedFile {
  const PickedFile({required this.name, required this.size, this.path, this.bytes});

  final String name;
  final int size;
  final String? path;
  final List<int>? bytes;

  bool get isPdf => name.toLowerCase().endsWith('.pdf');

  MultipartFile toMultipart({String? contentType}) {
    final type = contentType == null ? null : DioMediaType.parse(contentType);
    return bytes != null
        ? MultipartFile.fromBytes(bytes!, filename: name, contentType: type)
        : MultipartFile.fromFileSync(path!, filename: name, contentType: type);
  }
}

abstract interface class FilePicking {
  Future<PickedFile?> pickPdf();
}

class _PluginPicker implements FilePicking {
  @override
  Future<PickedFile?> pickPdf() async {
    final f = await FilePicker.pickFile(type: FileType.custom, allowedExtensions: const ['pdf']);
    if (f == null) return null;
    return PickedFile(name: f.name, size: await f.length() ?? 0, path: f.path, bytes: f.path == null ? await f.xFile.readAsBytes() : null);
  }
}

final filePickingProvider = Provider<FilePicking>((ref) => _PluginPicker());

/// Max CV size, checked before uploading (the server checks again: cv.maxBytes).
const cvMaxBytes = 5 * 1024 * 1024;

/// Client-side CV check: null when fine, else the error code we show (`err.<code>`).
String? checkCv(PickedFile f) {
  if (!f.isPdf) return 'CV_MUST_BE_PDF';
  if (f.size > cvMaxBytes) return 'CV_TOO_LARGE';
  return null;
}

/// Uploads a CV after the local checks. Throws [ApiError].
Future<FileInfo> uploadCv(Api api, PickedFile f, {ProgressCallback? onProgress}) async {
  final problem = checkCv(f);
  if (problem != null) throw ApiError(code: problem);
  return api.uploadFile(FilePurpose.cv, f.toMultipart(contentType: 'application/pdf'), onSendProgress: onProgress);
}

/// Opens a stored file (CV, proof…) through its 5-minute signed URL in the system viewer.
Future<void> openStoredFile(WidgetRef ref, int fileId) async {
  final url = await ref.read(apiProvider).fileDownloadUrl(fileId);
  final ok = await launchUrl(AppConfig.resolveFileUrl(url.url), mode: LaunchMode.externalApplication);
  if (!ok) throw const ApiError();
}

/// Human file size: 1.2 MB / 340 KB.
String fileSize(int bytes) => bytes >= 1024 * 1024 ? '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB' : '${(bytes / 1024).ceil()} KB';
