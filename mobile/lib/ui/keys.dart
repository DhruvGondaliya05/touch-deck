/// Safe key and media protocol tags matching `crates/protocol/src/codec.rs`.
class TdKey {
  const TdKey._();
  static const int ctrl = 1;
  static const int shift = 2;
  static const int alt = 3;
  static const int win = 4;

  static const int enter = 10;
  static const int backspace = 11;
  static const int tab = 12;
  static const int escape = 13;
  static const int delete = 14;
  static const int space = 15;
  static const int home = 16;
  static const int end = 17;
  static const int pageUp = 18;
  static const int pageDown = 19;
  static const int arrowLeft = 20;
  static const int arrowRight = 21;
  static const int arrowUp = 22;
  static const int arrowDown = 23;

  static const int keyA = 30;
  static const int keyC = 31;
  static const int keyF = 32;
  static const int keyS = 33;
  static const int keyV = 34;
  static const int keyW = 35;
  static const int keyX = 36;
  static const int keyY = 37;
  static const int keyZ = 38;
  static const int keyB = 39;

  static const int f5 = 74;

  static const int bracketLeft = 92;
  static const int bracketRight = 93;
}

class TdMedia {
  const TdMedia._();
  static const int playPause = 1;
  static const int next = 2;
  static const int previous = 3;
  static const int volumeDown = 4;
  static const int volumeUp = 5;
  static const int mute = 6;
}
