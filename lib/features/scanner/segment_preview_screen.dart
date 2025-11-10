import 'dart:typed_data';

import 'package:flutter/material.dart';

import 'models/text_segment.dart';

class SegmentPreviewScreen extends StatelessWidget {
  const SegmentPreviewScreen({
    super.key,
    required this.segments,
    this.scannedPreview,
    this.extractedText,
  });

  final List<TextSegment> segments;
  final Uint8List? scannedPreview;
  final String? extractedText;

  @override
  Widget build(BuildContext context) {
    final hasPreview = scannedPreview != null;
    final hasSegments = segments.isNotEmpty;

    if (!hasPreview && !hasSegments) {
      return Scaffold(
        appBar: AppBar(title: const Text('قطعات متن شناسایی شده')),
        body: const Center(child: Text('ناحیه‌ای برای نمایش یافت نشد.')),
      );
    }

    return Scaffold(
      appBar: AppBar(title: const Text('قطعات متن شناسایی شده')),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          if (hasPreview)
            Card(
              elevation: 2,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Image.memory(scannedPreview!, fit: BoxFit.contain),
              ),
            ),
          if ((extractedText ?? '').isNotEmpty)
            Card(
              elevation: 1,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Text(
                  extractedText!,
                  textAlign: TextAlign.right,
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              ),
            ),
          if (hasSegments)
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                crossAxisSpacing: 12,
                mainAxisSpacing: 12,
              ),
              itemCount: segments.length,
              itemBuilder: (context, index) {
                final segment = segments[index];
                return Card(
                  elevation: 2,
                  child: Column(
                    children: [
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.all(8),
                          child: Image.memory(
                            segment.imageBytes,
                            fit: BoxFit.contain,
                          ),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        child: Text(
                          'x: ${segment.bounds.left.toStringAsFixed(0)}, '
                          'y: ${segment.bounds.top.toStringAsFixed(0)}',
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(8, 4, 8, 12),
                        child: TextFormField(
                          initialValue: segment.text,
                          readOnly: true,
                          maxLines: null,
                          textAlign: TextAlign.right,
                          decoration: const InputDecoration(
                            labelText: 'متن تشخیص داده شده',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            )
          else
            Padding(
              padding: const EdgeInsets.only(top: 24),
              child: Text(
                'ناحیه‌ای برای نمایش یافت نشد.',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            ),
        ],
      ),
    );
  }
}
