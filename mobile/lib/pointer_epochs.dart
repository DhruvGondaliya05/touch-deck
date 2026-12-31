/// Shared monotonic gesture epoch counters across all full-screen controllers
/// so switching between Trackpad and Presentation never sends a stale
/// `epoch <= closed_epoch` datagram to the PC's `PointerTracker`.
class TdEpochs {
  TdEpochs._();

  static int _pointer = 1;
  static int _scroll = 1;

  static int currentPointer() => _pointer;
  static int nextPointer() => ++_pointer;

  static int currentScroll() => _scroll;
  static int nextScroll() => ++_scroll;
}
