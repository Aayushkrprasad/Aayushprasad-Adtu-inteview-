import 'package:file_picker/file_picker.dart';

import '../models/carebook_models.dart';
import 'carebook_api.dart';

Future<(PendingAttachment?, String?)> pickValidatedDocument() async {
  try {
    final PlatformFile? file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: const ['pdf', 'jpg', 'jpeg'],
    );
    if (file == null) return (null, null);

    final int? declaredLength = await file.length();
    if (declaredLength != null && declaredLength > kMaxUploadBytes) {
      return (null, 'File exceeds 2 MB limit (max 2 MB PDF/JPG).');
    }

    final bytes = await file.readAsBytes();
    if (bytes.isEmpty) {
      return (null, 'Could not read selected file bytes.');
    }
    if (bytes.length > kMaxUploadBytes) {
      return (null, 'File exceeds 2 MB limit (max 2 MB PDF/JPG).');
    }

    final ext = (file.extension ?? '').toLowerCase();
    final mime = ext == 'pdf'
        ? 'application/pdf'
        : (ext == 'jpg' || ext == 'jpeg')
            ? 'image/jpeg'
            : '';
    if (!kAllowedMimeTypes.contains(mime)) {
      return (null, 'Only PDF and JPG files are allowed.');
    }

    return (
      PendingAttachment(
        fileName: file.name,
        contentType: mime,
        bytes: bytes,
      ),
      null,
    );
  } catch (e) {
    return (null, 'File picker error: $e');
  }
}
