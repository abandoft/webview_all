import 'dart:io';
import 'dart:typed_data';

import 'resource_file.dart';

Future<ResourceFile> openResourceFile(String path) async {
  final file = File(path);
  if (!file.isAbsolute) {
    throw ArgumentError.value(
      path,
      'path',
      'A resource file must be absolute.',
    );
  }
  return _ResourceFile(await file.open());
}

class _ResourceFile implements ResourceFile {
  _ResourceFile(this.handle);

  final RandomAccessFile handle;
  @override
  Future<int> length() => handle.length();
  @override
  Future<void> seek(int offset) async => handle.setPosition(offset);
  @override
  Future<Uint8List> read(int count) => handle.read(count);
  @override
  Future<void> close() async => handle.close();
}
