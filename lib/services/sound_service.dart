import 'package:flutter/services.dart';

enum AsmSoundType {
  tap,
  success,
  cash,
  scan,
  error,
  warning,
  delete,
  notify,
  unlock,
  sync,
}

enum AsmSoundPack {
  crystal,
  posPro,
  softZen,
  cyber,
}

class AsmSoundEngine {
  static const MethodChannel _channel = MethodChannel('com.asm.accountant/native');

  static bool soundEnabled = true;
  static bool hapticsEnabled = true;
  static AsmSoundPack pack = AsmSoundPack.crystal;
  static double volume = 0.75;

  static String packCode(AsmSoundPack p) {
    switch (p) {
      case AsmSoundPack.crystal:
        return 'crystal';
      case AsmSoundPack.posPro:
        return 'pos_pro';
      case AsmSoundPack.softZen:
        return 'soft_zen';
      case AsmSoundPack.cyber:
        return 'cyber';
    }
  }

  static String packLabel(AsmSoundPack p, bool isAr) {
    switch (p) {
      case AsmSoundPack.crystal:
        return isAr ? 'كريستال عصري 2026' : 'Crystal Modern 2026';
      case AsmSoundPack.posPro:
        return isAr ? 'كاشير احترافي POS' : 'POS Pro Cash';
      case AsmSoundPack.softZen:
        return isAr ? 'هادئ ناعم' : 'Soft Zen';
      case AsmSoundPack.cyber:
        return isAr ? 'سايبر رقمي' : 'Cyber Synth';
    }
  }

  static Future<void> play(AsmSoundType type) async {
    if (hapticsEnabled) {
      try {
        switch (type) {
          case AsmSoundType.tap:
            HapticFeedback.selectionClick();
            break;
          case AsmSoundType.success:
          case AsmSoundType.cash:
          case AsmSoundType.unlock:
            HapticFeedback.mediumImpact();
            break;
          case AsmSoundType.error:
          case AsmSoundType.warning:
          case AsmSoundType.delete:
            HapticFeedback.heavyImpact();
            break;
          case AsmSoundType.scan:
          case AsmSoundType.notify:
          case AsmSoundType.sync:
            HapticFeedback.lightImpact();
            break;
        }
      } catch (_) {}
    }

    if (!soundEnabled || volume <= 0.01) return;
    try {
      await _channel.invokeMethod('playSound', {
        'type': type.name,
        'pack': packCode(pack),
        'volume': volume.clamp(0.0, 1.0),
      });
    } catch (_) {
      try {
        await SystemSound.play(SystemSoundType.click);
      } catch (_) {}
    }
  }
}
