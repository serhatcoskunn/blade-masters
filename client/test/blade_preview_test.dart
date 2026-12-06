import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit_blade_client/game/art.dart';
import 'package:orbit_blade_client/game/orbit_blade_game.dart';
import 'package:orbit_blade_client/models/blade_catalog.dart';
import 'package:orbit_blade_client/network/network_service.dart';
import 'package:orbit_blade_client/overlays/shop_modal_overlay.dart';
import 'package:orbit_blade_client/services/storage_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('blade sprites render', (tester) async {
    final out = Platform.environment['PREVIEW_OUT'];
    await tester.runAsync(() async {
      final art = GameArt();
      final rec = ui.PictureRecorder();
      final c = Canvas(rec);
      c.drawRect(const Rect.fromLTWH(0, 0, 900, 200), Paint()..color = const Color(0xFF3B4252));
      for (int i = 0; i < kBladeCatalog.length; i++) {
        c.save();
        c.translate(75.0 + i * 145, 100);
        c.scale(2.0);
        art.blade(kBladeCatalog[i]).draw(c, 0, 0, Paint(), 0.95);
        c.restore();
      }
      final img = await rec.endRecording().toImage(900, 200);
      final png = await img.toByteData(format: ui.ImageByteFormat.png);
      if (out != null) File(out).writeAsBytesSync(png!.buffer.asUint8List());
    });
  });

  testWidgets('shop cards fit on a phone in landscape', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await StorageService.init();
    tester.view.physicalSize = const Size(2532, 1170);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final game = OrbitBladeGame(network: NetworkService());
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: ShopModalOverlay(game: game, onClose: () {}))));
    await tester.pump(const Duration(milliseconds: 500));
    expect(tester.takeException(), isNull);
  });
}
