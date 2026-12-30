import 'dart:math';
import 'dart:typed_data';

import '../../managers/sendspin/visualizer_manager.dart';

/// A made-up song at 108 beats a minute, for the pictures in the picker. No
/// sound is played or measured for them.
SoundFrame demoSong(double t, {double step = 1 / 60}) {
  const bands = 64;
  final values = Float32List(6 + bands * 2);
  double hash(num n) {
    final x = sin(n * 127.1) * 43758.5453;
    return x - x.floorToDouble();
  }

  double bump(double i, double at, double width) =>
      exp(-pow((i - at) / width, 2).toDouble());
  final beats = t * 108 / 60;
  final beat = beats.floor();
  final into = beats - beat;
  final kick = exp(-into * 5.5);
  final snare = beat.isOdd ? exp(-into * 6.5) : 0.0;
  final eighth = beats * 2;
  final hat =
      exp(-(eighth - eighth.floor()) * 7) * (.55 + .45 * hash(eighth.floor()));
  final root = const [5, 8, 3, 6][beat ~/ 4 % 4];
  for (var side = 0; side < 2; side++) {
    for (var i = 0; i < bands; i++) {
      final band = i.toDouble();
      var v = .1 * (1 - i / 63) + .025;
      v += kick * 1.05 * bump(band, 2, 3.4);
      v += .5 * bump(band, root + 4, 2.6);
      v += snare * .62 * bump(band, 27, 10) * (.7 + .3 * hash(i + beat * 3));
      v += hat * .5 * bump(band, 53, 8) * (.6 + .4 * hash(i * 5 + beat));
      for (var h = 0; h < 6; h++) {
        final center =
            root * 1.6 + 11 + h * 6.3 + 1.6 * sin(t * .5 + h * 2.1 + side * .9);
        final level =
            (.86 - h * .07) *
            (.5 + .5 * sin(t * (1.1 + h * .37) + h * 1.9 + side * 1.4));
        v += level * .8 * bump(band, center, 1.7);
      }
      values[6 + side * bands + i] = 1 - exp(-v * 1.35);
    }
  }
  double average(int from, int to) {
    var sum = 0.0;
    for (var i = from; i < to; i++) {
      sum += values[6 + i] + values[6 + bands + i];
    }
    return sum / (2 * (to - from));
  }

  values[0] = .7;
  values[1] = average(0, 9);
  values[2] = average(9, 38);
  values[3] = average(38, bands);
  values[4] = kick;
  values[5] = ((t - step) * 108 / 60).floor() < beat ? 1 : 0;
  return SoundFrame(values);
}
