import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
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

  /// A photo/screenshot or a PDF (proofs, chat attachments). Photos come back compressed as JPEG.
  Future<PickedFile?> pickProof();

  /// A picture only (profile and nickname pictures), compressed as JPEG.
  Future<PickedFile?> pickPhoto();
}

class _PluginPicker implements FilePicking {
  @override
  Future<PickedFile?> pickPdf() async {
    final f = await FilePicker.pickFile(type: FileType.custom, allowedExtensions: const ['pdf']);
    if (f == null) return null;
    return PickedFile(name: f.name, size: await f.length() ?? 0, path: f.path, bytes: f.path == null ? await f.xFile.readAsBytes() : null);
  }

  @override
  Future<PickedFile?> pickProof() async {
    final f = await FilePicker.pickFile(type: FileType.custom, allowedExtensions: const ['jpg', 'jpeg', 'png', 'webp', 'pdf']);
    if (f == null) return null;
    final bytes = await f.xFile.readAsBytes();
    if (f.name.toLowerCase().endsWith('.pdf')) return PickedFile(name: f.name, size: bytes.length, bytes: bytes);
    return compressImage(f.name, bytes);
  }

  @override
  Future<PickedFile?> pickPhoto() async {
    final f = await FilePicker.pickFile(type: FileType.image);
    if (f == null) return null;
    return compressImage(f.name, await f.xFile.readAsBytes());
  }
}

/// Screenshots straight from a phone are often 3-8 MB; 1600 px JPEG at 80% keeps them readable at a few hundred KB.
Future<PickedFile> compressImage(String name, Uint8List bytes) async {
  try {
    final small = await FlutterImageCompress.compressWithList(bytes, minWidth: 1600, minHeight: 1600, quality: 80);
    if (small.isNotEmpty && small.length < bytes.length) {
      final base = name.contains('.') ? name.substring(0, name.lastIndexOf('.')) : name;
      return PickedFile(name: '$base.jpg', size: small.length, bytes: small);
    }
  } catch (_) {
    // unsupported format on this device: send the original
  }
  return PickedFile(name: name, size: bytes.length, bytes: bytes);
}

/// Proofs and chat attachments (server: proof.maxBytes, 10 MB by default).
const proofMaxBytes = 10 * 1024 * 1024;

String _mimeOf(String name) {
  final n = name.toLowerCase();
  if (n.endsWith('.pdf')) return 'application/pdf';
  if (n.endsWith('.png')) return 'image/png';
  if (n.endsWith('.webp')) return 'image/webp';
  return 'image/jpeg';
}

/// Uploads a proof / attachment image or PDF after the local size check. Throws [ApiError].
Future<FileInfo> uploadProof(Api api, PickedFile f, {FilePurpose purpose = FilePurpose.proof, ProgressCallback? onProgress}) async {
  if (f.size > proofMaxBytes) throw const ApiError(code: 'FILE_TOO_LARGE');
  return api.uploadFile(purpose, f.toMultipart(contentType: _mimeOf(f.name)), onSendProgress: onProgress);
}

final filePickingProvider = Provider<FilePicking>((ref) => _PluginPicker());

/// Uploads a picture as PHOTO (same size limit as proofs on the server). Throws [ApiError].
Future<FileInfo> uploadPhoto(Api api, PickedFile f) async {
  if (f.size > proofMaxBytes) throw const ApiError(code: 'FILE_TOO_LARGE');
  return api.uploadFile(FilePurpose.photo, f.toMultipart(contentType: _mimeOf(f.name)));
}

/// The signed URL of a stored file (valid a few minutes; refetched with the page).
final fileUrlProvider = FutureProvider.autoDispose.family<Uri, int>((ref, fileId) async {
  final url = await ref.watch(apiProvider).fileDownloadUrl(fileId);
  return AppConfig.resolveFileUrl(url.url);
});

/// Opens a stored file (proof, attachment…) through its 5-minute signed URL in the system viewer.
Future<void> openStoredFile(WidgetRef ref, int fileId) async {
  final url = await ref.read(apiProvider).fileDownloadUrl(fileId);
  final ok = await launchUrl(AppConfig.resolveFileUrl(url.url), mode: LaunchMode.externalApplication);
  if (!ok) throw const ApiError();
}

/// Human file size: 1.2 MB / 340 KB.
String fileSize(int bytes) => bytes >= 1024 * 1024 ? '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB' : '${(bytes / 1024).ceil()} KB';
