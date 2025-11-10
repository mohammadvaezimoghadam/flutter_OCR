import 'dart:typed_data';

import 'text_segment.dart';

class SegmentationResult {
  const SegmentationResult({
    required this.scannedPreview,
    required this.segments,
    required this.extractedText,
  });

  final Uint8List scannedPreview;
  final List<TextSegment> segments;
  final String extractedText;
}
