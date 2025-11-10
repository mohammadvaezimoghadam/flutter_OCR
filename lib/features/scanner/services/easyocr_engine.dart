import 'dart:async';

import '../models/ocr_result.dart';

class EasyOCREngine {
  EasyOCREngine._();

  static final EasyOCREngine instance = EasyOCREngine._();

  bool _isInitialized = false;

  Future<void> ensureInitialized() async {
    if (_isInitialized) return;
    // TODO: Load detection and recognition models using pytorch_lite once
    // TorchScript-compatible weights are available.
    _isInitialized = true;
  }

  Future<List<OcrResult>> runOcr(String imagePath) async {
    if (!_isInitialized) {
      await ensureInitialized();
    }

    // TODO: Replace placeholder implementation with EasyOCR inference. This
    // currently returns no results so the UI can stay responsive until the
    // engine integration is completed.
    return const <OcrResult>[];
  }
}
