import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

enum GpuResult { done, stopped, failed }

/// Lets Kokoro run on the GPU. The native side is in
/// android/app/src/main/cpp/runtime.cc.
class Gpu {
  Gpu._(DynamicLibrary library)
    : _use = library.lookupFunction<Void Function(Int32), void Function(int)>(
        'hearsay_gpu_use',
      ),
      _stop = library.lookupFunction<Void Function(Int32), void Function(int)>(
        'hearsay_gpu_stop',
      ),
      _result = library.lookupFunction<Int32 Function(), int Function()>(
        'hearsay_gpu_result',
      ),
      _message = library
          .lookupFunction<Pointer<Utf8> Function(), Pointer<Utf8> Function()>(
            'hearsay_gpu_message',
          );

  /// Null if the app was built without support for the GPU, or if the phone's
  /// GPU can't run the model.
  static final Gpu? instance = _open();

  static Gpu? _open() {
    if (!Platform.isAndroid && !Platform.isLinux) return null;
    try {
      final library = DynamicLibrary.open('libonnxruntime.so');
      final supported = library
          .lookupFunction<Int32 Function(), int Function()>(
            'hearsay_gpu_supported',
          );
      return supported() == 0 ? null : Gpu._(library);
    } on ArgumentError {
      return null;
    }
  }

  final void Function(int) _use;
  final void Function(int) _stop;
  final int Function() _result;
  final Pointer<Utf8> Function() _message;

  /// Whether models that this isolate opens next run on the GPU. Don't wait for
  /// anything between this and opening the model.
  void use(bool on) => _use(on ? 1 : 0);

  /// Stops work on the GPU at once, or allows it again, in all isolates.
  void stop(bool stop) => _stop(stop ? 1 : 0);

  /// How the work since the last call went, in this isolate.
  GpuResult takeResult() => GpuResult.values[_result()];

  String get message => _message().toDartString();
}
