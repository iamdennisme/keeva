import 'dart:typed_data';

/// Cleans up writable buffers without copying read-only views.
void wipeBytes(Uint8List? bytes) {
  if (bytes == null || bytes.isEmpty) return;
  try {
    bytes.fillRange(0, bytes.length, 0);
  } on UnsupportedError {
    // The platform codec can return an unmodifiable typed-data view.
  }
}
