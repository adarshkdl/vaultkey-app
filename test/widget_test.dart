// Checks that the VaultKey web app is bundled correctly into the Flutter app.
// (The WebView itself needs a device; see README for running on Android / iOS.)

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('entry page loads the bundled CSS and JS', () async {
    final html = await rootBundle.loadString('web_app/index.html');
    expect(html, contains('href="dist/vaultkey.css"'));
    expect(html, contains('src="dist/vaultkey.js"'));
    expect(html, contains('id="vault-container"'));
  });

  test('built CSS and JS are bundled and non-empty', () async {
    final js = await rootBundle.loadString('web_app/dist/vaultkey.js');
    final css = await rootBundle.loadString('web_app/dist/vaultkey.css');
    expect(js.length, greaterThan(100000));
    expect(js, contains('function renderVault'));
    expect(css.length, greaterThan(10000));
  });

  test('every asset folder the app uses is bundled', () async {
    final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
    final assets = manifest.listAssets();
    for (final folder in ['apps', 'banks', 'cards', 'categories', 'databases', 'ids', 'mail', 'social', 'web']) {
      expect(assets.any((a) => a.startsWith('web_app/assets/$folder/')), isTrue, reason: 'missing assets/$folder');
    }
    expect(assets, contains('web_app/assets/banks/sbi.svg'));
    expect(assets, contains('web_app/assets/ids/aadhaar.svg'));
  });
}
