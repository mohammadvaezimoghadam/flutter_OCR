import 'dart:typed_data';
import 'dart:ui';

class TextSegment {
  const TextSegment({
    required this.imageBytes,
    required this.bounds,
    this.text = '',
  });

  final Uint8List imageBytes;
  final Rect bounds;
  final String text;

  TextSegment copyWith({String? text}) => TextSegment(
        imageBytes: imageBytes,
        bounds: bounds,
        text: text ?? this.text,
      );
}
