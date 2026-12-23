import 'package:flutter/services.dart';

const _channel = MethodChannel('cardroom/sound');

/// Hands a WAV file to the device, ready to play at once.
Future<void> loadSound(String id, Uint8List wav) =>
    _channel.invokeMethod<void>('load', {'id': id, 'wav': wav});

/// Plays a loaded sound over anything already playing. [volume] is 0 to 1.
Future<void> playSound(String id, double volume) =>
    _channel.invokeMethod<void>('play', {'id': id, 'volume': volume});
