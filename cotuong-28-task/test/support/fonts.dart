import 'dart:io';

import 'package:flutter/services.dart';

/// Phông mặc định của flutter_test rộng hơn thật, làm sai kết quả đo tràn.
Future<void> loadFonts() async {
  final dir =
      '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts';
  for (final family in ['Roboto', 'Georgia']) {
    final loader = FontLoader(family);
    for (final weight in ['Regular', 'Medium', 'Bold']) {
      final bytes = File('$dir/Roboto-$weight.ttf').readAsBytes();
      loader.addFont(bytes.then(ByteData.sublistView));
    }
    await loader.load();
  }
}
