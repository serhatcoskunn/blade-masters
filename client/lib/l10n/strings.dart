import 'dart:ui' as ui;

/// Minimal TR / EN text table. Turkish when the device language is Turkish,
/// English otherwise.
class L10n {
  L10n._();

  static bool get isTurkish => ui.PlatformDispatcher.instance.locale.languageCode == 'tr';

  static String _t(String tr, String en) => isTurkish ? tr : en;

  // Showdown banner (last 2 players)
  static String get showdown => _t('HESAPLAŞMA', 'SHOWDOWN');
  static String get lastTwo => _t('Son 2 kişi', 'Final 2');

  // Victory banner (last one standing, before the results screen)
  static String get champion => _t('ŞAMPİYON!', 'CHAMPION!');
  static String get lastStanding => _t('Arenada son kalan sensin', 'Last one standing');
  static String get topOfArena => _t('Arenanın zirvesindesin', 'Top of the arena');
}
