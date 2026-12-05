// VaultKey mobile shell.
//
// Runs the VaultKey web app (bundled offline in web_app/) inside a native WebView and adds the
// things a phone app needs: Android back-button handling, the system clipboard for copy buttons,
// opening website links in the browser, status-bar / safe-area styling that follows the web
// app's Light / Dark / Auto theme (reported over the VaultKeyTheme channel), and saving, sharing
// and opening encrypted backup files for Backup & Restore (the VaultKeyFiles channel).
// The web app itself is unchanged; see tool/sync_web_app.sh for how it is copied in.

import 'dart:async';
import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';

const _entryAsset = 'web_app/index.html';

/// Backup files are small JSON; anything much bigger is not a VaultKey backup.
const _maxBackupFileBytes = 20 * 1024 * 1024;

/// A file-request failure whose message is shown to the user as-is.
class _FileRequestError implements Exception {
  const _FileRequestError(this.message);

  final String message;
}

/// Shell colours per theme, matching the web app's top bar and page background
/// (light: white / Tailwind slate-50; dark: DARK_SURFACE / DARK_PAGE in its tailwind.config.js).
class _ShellColors {
  const _ShellColors({required this.header, required this.page, required this.dark});

  final Color header;
  final Color page;
  final bool dark;

  static const light = _ShellColors(header: Color(0xFFFFFFFF), page: Color(0xFFF8FAFC), dark: false);
  static const night = _ShellColors(header: Color(0xFF131C2E), page: Color(0xFF0B1120), dark: true);

  SystemUiOverlayStyle get overlayStyle {
    final icons = dark ? Brightness.light : Brightness.dark;
    return SystemUiOverlayStyle(
      statusBarColor: header,
      statusBarIconBrightness: icons, // Android
      statusBarBrightness: dark ? Brightness.dark : Brightness.light, // iOS
      systemNavigationBarColor: page,
      systemNavigationBarIconBrightness: icons,
    );
  }
}

/// The web app's default theme is Auto (dark 7 PM – 7 AM, see src/js/ui/theme.js there). Used for
/// the loading screen until the page reports the theme the user actually chose.
bool _isNightTime() {
  final hour = DateTime.now().hour;
  return hour >= 19 || hour < 7;
}

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const VaultKeyApp());
}

class VaultKeyApp extends StatelessWidget {
  const VaultKeyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'VaultKey',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF4F46E5))),
      // webview_flutter only has Android, iOS and macOS implementations. On other targets (e.g. Chrome)
      // creating the WebView would throw, so explain instead.
      home: WebViewPlatform.instance == null ? const _UnsupportedPlatformScreen() : const VaultScreen(),
    );
  }
}

class _UnsupportedPlatformScreen extends StatelessWidget {
  const _UnsupportedPlatformScreen();

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      body: Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'The VaultKey app runs on Android and iOS.\n\n'
            'To use VaultKey in a browser, open vaultkey_password_manager.html from the '
            'Password Manager web project.',
            textAlign: TextAlign.center,
          ),
        ),
      ),
    );
  }
}

class VaultScreen extends StatefulWidget {
  const VaultScreen({super.key});

  @override
  State<VaultScreen> createState() => _VaultScreenState();
}

class _VaultScreenState extends State<VaultScreen> {
  late final WebViewController _controller;
  bool _loading = true;
  _ShellColors _colors = _isNightTime() ? _ShellColors.night : _ShellColors.light;

  /// Injected after each page load. Bridges copy-to-clipboard and external links to Flutter.
  static const _bridgeJs = r'''
(() => {
  if (window.__vaultKeyNative) return;
  window.__vaultKeyNative = true;

  // Copy buttons call document.execCommand('copy') on a temporary read-only <textarea>.
  // Send that text to the system clipboard instead (WebView copy support varies by device).
  const nativeExec = document.execCommand.bind(document);
  document.execCommand = function (command, ...rest) {
    if (String(command).toLowerCase() === 'copy') {
      const boxes = document.querySelectorAll('textarea[readonly]');
      const box = boxes[boxes.length - 1];
      if (box && box.value) {
        VaultKeyClipboard.postMessage(box.value);
        return true;
      }
    }
    return nativeExec(command, ...rest);
  };

  // Website links open in the phone's browser, not inside the app.
  document.addEventListener('click', (event) => {
    const link = event.target.closest && event.target.closest('a[href]');
    if (link && /^https?:/i.test(link.href)) {
      event.preventDefault();
      VaultKeyLinks.postMessage(link.href);
    }
  }, true);
})();
''';

  /// Android back button: close an open dialog / the menu first; returns true if it did.
  static const _backJs = r'''
(() => {
  const modalOpen = ['item-modal', 'generator-modal', 'delete-modal', 'backup-modal', 'picker-sheet']
    .some((id) => { const m = document.getElementById(id); return m && !m.classList.contains('hidden'); });
  const sidebar = document.getElementById('sidebar');
  const menuOpen = sidebar && window.innerWidth < 1024 && !sidebar.classList.contains('-translate-x-full');
  if (modalOpen || menuOpen) {
    document.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape' }));
    return true;
  }
  return false;
})()
''';

  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(_colors.page)
      ..addJavaScriptChannel(
        'VaultKeyClipboard',
        onMessageReceived: (message) {
          Clipboard.setData(ClipboardData(text: message.message));
        },
      )
      ..addJavaScriptChannel(
        'VaultKeyLinks',
        onMessageReceived: (message) {
          _openExternal(message.message);
        },
      )
      // The web app posts 'dark' or 'light' on load, when the user changes the theme, and when
      // Auto switches at its set hours.
      ..addJavaScriptChannel(
        'VaultKeyTheme',
        onMessageReceived: (message) {
          _applyTheme(dark: message.message == 'dark');
        },
      )
      // Backup & Restore (src/js/ui/backup.js in the web app): save / share / pick a backup file.
      ..addJavaScriptChannel(
        'VaultKeyFiles',
        onMessageReceived: (message) {
          unawaited(_handleFileRequest(message.message));
        },
      )
      ..setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: (request) {
            final uri = Uri.tryParse(request.url);
            // Only the bundled app loads inside the WebView; web / mail / phone links open outside.
            if (uri != null && const {'http', 'https', 'mailto', 'tel'}.contains(uri.scheme)) {
              _openExternal(request.url);
              return NavigationDecision.prevent;
            }
            return NavigationDecision.navigate;
          },
          onPageFinished: (_) async {
            await _controller.runJavaScript(_bridgeJs);
            if (mounted) setState(() => _loading = false);
          },
        ),
      )
      ..loadFlutterAsset(_entryAsset);
  }

  void _applyTheme({required bool dark}) {
    final colors = dark ? _ShellColors.night : _ShellColors.light;
    if (!mounted || identical(colors, _colors)) return;
    setState(() => _colors = colors);
    unawaited(_controller.setBackgroundColor(colors.page));
  }

  Future<void> _openExternal(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null) return;
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  /// Handles a { id, op, ... } request from the web app and answers through
  /// window.__vaultKeyFilesReply(id, { ok, result } | { ok: false, message }).
  Future<void> _handleFileRequest(String raw) async {
    final Object? id;
    final Map<String, dynamic> request;
    try {
      request = jsonDecode(raw) as Map<String, dynamic>;
      id = request['id'];
    } catch (_) {
      return;
    }

    Map<String, Object?> reply;
    try {
      final result = await switch (request['op']) {
        'save' => _saveBackupFile(request),
        'share' => _shareBackupFile(request),
        'pick' => _pickBackupFile(),
        final op => throw _FileRequestError('Unknown file request: $op'),
      };
      reply = {'ok': true, 'result': result};
    } on _FileRequestError catch (e) {
      reply = {'ok': false, 'message': e.message};
    } on PlatformException catch (e) {
      reply = {'ok': false, 'message': e.message ?? e.code};
    } catch (e) {
      reply = {'ok': false, 'message': 'Something went wrong: $e'};
    }
    if (!mounted) return;
    await _controller.runJavaScript(
      'window.__vaultKeyFilesReply && window.__vaultKeyFilesReply(${jsonEncode(id)}, ${jsonEncode(reply)});',
    );
  }

  /// Lets the user choose where to save the backup (Android's save dialog / iOS Files).
  Future<Map<String, Object?>> _saveBackupFile(Map<String, dynamic> request) async {
    final uri = await FilePicker.saveFile(
      fileName: request['fileName'] as String,
      bytes: utf8.encode(request['content'] as String),
      dialogTitle: 'Save VaultKey backup',
    );
    return {'done': uri != null};
  }

  /// Opens the share sheet (Drive, Gmail, WhatsApp, Nearby Share…) with the backup file.
  Future<Map<String, Object?>> _shareBackupFile(Map<String, dynamic> request) async {
    final box = context.findRenderObject() as RenderBox?;
    final result = await SharePlus.instance.share(
      ShareParams(
        files: [XFile.fromData(utf8.encode(request['content'] as String), mimeType: 'application/octet-stream')],
        fileNameOverrides: [request['fileName'] as String],
        subject: 'VaultKey backup',
        // Required on iPad, where the share sheet is a popover.
        sharePositionOrigin: box == null ? null : box.localToGlobal(Offset.zero) & box.size,
      ),
    );
    // Some Android targets cannot report the outcome (unavailable); treat that as shared.
    return {'done': result.status != ShareResultStatus.dismissed};
  }

  /// Lets the user pick a backup file; returns null if they cancel.
  Future<Map<String, Object?>?> _pickBackupFile() async {
    final file = await FilePicker.pickFile(dialogTitle: 'Choose VaultKey backup');
    if (file == null) return null;
    final length = file.lengthSync() ?? await file.length();
    if (length != null && length > _maxBackupFileBytes) {
      throw _FileRequestError('${file.name}: this file is too large to be a VaultKey backup.');
    }
    final bytes = await file.readAsBytes();
    return {'fileName': file.name, 'content': utf8.decode(bytes, allowMalformed: true)};
  }

  Future<void> _handleBack() async {
    final result = await _controller.runJavaScriptReturningResult(_backJs);
    final handled = result == true || result.toString() == 'true';
    if (!handled) await SystemNavigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: _colors.overlayStyle,
      child: PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) unawaited(_handleBack());
        },
        child: Scaffold(
          backgroundColor: _colors.header,
          body: SafeArea(
            bottom: false,
            child: Stack(
              children: [
                ColoredBox(
                  color: _colors.page,
                  child: WebViewWidget(controller: _controller),
                ),
                if (_loading)
                  ColoredBox(
                    color: _colors.page,
                    child: const Center(child: CircularProgressIndicator()),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
