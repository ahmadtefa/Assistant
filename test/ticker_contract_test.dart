import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:kayan_assistant/presentation/playlist.dart';
import 'package:kayan_assistant/tv/tv_controller.dart';
import 'package:kayan_assistant/tv/tv_screen.dart';

import 'fake_screen.dart';

/// The screen's own ticker contract: the names, the ranges, and a part update
/// that never sends an empty field.
void main() {
  late FakeScreen screen;
  late TvController tv;

  setUp(() async {
    screen = FakeScreen();
    await screen.start();
    tv = TvController(clientName: 'أحمد', role: 'manager');
  });

  tearDown(() async {
    tv.dispose();
    await screen.stop();
  });

  Future<void> pair() async {
    await tv.pair(
      TvScreen(
        id: 'screen-1',
        name: 'شاشة السيرفر',
        ip: '127.0.0.1',
        port: screen.port,
      ),
      FakeScreen.pin,
    );
  }

  test('the strip goes out with the names the screen reads', () async {
    await pair();
    final bool ok = await tv.setTicker(
      enabled: true,
      text: 'اجتماع الساعة عشر',
      speed: 120,
      direction: TickerDirection.leftToRight,
      noBackground: true,
      textColor: 0xFFFFFFFF,
      fontFamily: 'Almarai',
      fontSize: 44,
      x: 0.3,
      y: 0.2,
      width: 0.6,
    );
    expect(ok, isTrue);
    final Map<String, dynamic> sent = screen.ticker!;
    expect(sent['enabled'], isTrue);
    expect(sent['text'], 'اجتماع الساعة عشر');
    expect(sent['speed'], 120);
    expect(sent['direction'], 'ltr');
    expect(sent['background'], 'transparent');
    expect(sent['color'], '#FFFFFF');
    expect(sent['fontFamily'], 'Almarai');
    expect(sent['fontSize'], 44);
    expect(sent['x'], 0.3);
    expect(sent['y'], 0.2);
    expect(sent['width'], 0.6);
    // Nothing empty travels: the screen keeps what it has for a missing field.
    expect(sent.values.where((Object? v) => v is String && v.isEmpty), isEmpty);
  });

  test('right to left and a plain colour are sent the screen way', () async {
    await pair();
    await tv.setTicker(
      enabled: true,
      text: 'خبر',
      direction: TickerDirection.rightToLeft,
      background: 0xFF333333,
      noBackground: false,
      textColor: 0xFFC62828,
    );
    final Map<String, dynamic> sent = screen.ticker!;
    expect(sent['direction'], 'rtl');
    expect(sent['background'], '#333333');
    expect(sent['color'], '#C62828');
  });

  test('a font the screen does not have is asked for as the system one',
      () async {
    await pair();
    await tv.setTicker(
      enabled: true,
      text: 'خبر',
      fontFamily: 'Comic Sans',
    );
    expect(screen.ticker!['fontFamily'], 'system');
  });

  test('hiding the top bar goes to the screen own display switch', () async {
    await pair();
    expect(await tv.setHeaderVisible(false), isTrue);
    expect(screen.headerVisible, isFalse);
    expect(await tv.setHeaderVisible(true), isTrue);
    expect(screen.headerVisible, isTrue);
  });

  test('the company name and logo reach the screen with the picture',
      () async {
    await pair();
    final CompanyBrand brand = CompanyBrand(
      name: 'كيان',
      logoPath: 'C:\\صور\\kayan-logo.png',
    );
    final bool ok = await tv.applyBrand(
      brand,
      readLogo: () async => Uint8List.fromList(<int>[1, 2, 3, 4, 5]),
    );
    expect(ok, isTrue);
    expect(screen.brandLogoFile, 'kayan-logo.png');
    expect(screen.brandLogoBytes, 5);
    expect(screen.brandName, 'كيان');
  });
}
