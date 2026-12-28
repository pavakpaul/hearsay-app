import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter/webview_flutter.dart';

import 'text.dart';

const _maxText = 500000;

/// The text that assets/extract.js found, or null if there is no page yet.
/// The script runs inside the page, which can change what it returns. So its
/// limits don't count, and the length has to be checked here.
({bool sure, String text})? pageText(Object? found) {
  // Android gives the text as JSON once more, which makes it longer.
  for (var i = 0; i < 2 && found is String; i++) {
    if (found.length > 8 * _maxText) throw const PageTooLong();
    found = jsonDecode(found);
  }
  if (found case {'sure': bool sure, 'text': String text}) {
    if (text.length > _maxText) text = text.substring(0, _maxText);
    return (sure: sure, text: text);
  }
  return null;
}

class PageTooLong implements Exception {
  const PageTooLong();
}

/// The site that a page is from. A page can choose the start of a long name,
/// so the end is what has to stay visible.
class SiteName extends StatelessWidget {
  const SiteName(this.host, {super.key});
  final String host;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    reverse: true,
    child: Text(host),
  );
}

/// Opens a page as a browser would, and returns its main text once it's there.
/// The page stays visible, so that you can log in or close a notice.
class PageReader extends StatefulWidget {
  const PageReader(this.link, {this.save = false, super.key});
  final Uri link;
  final bool save; // as a file, instead of reading it aloud

  @override
  State<PageReader> createState() => _PageReaderState();
}

class _PageReaderState extends State<PageReader> {
  late final WebViewController _page;
  late final Future<String> _script = rootBundle.loadString(
    'assets/extract.js',
  );
  Timer? _timer;
  var _attempts = 0;
  var _asked = false; // by hand, so that any text will do
  var _failed = false;
  var _done = false;
  var _extracting = false;
  var _unsure = false; // there is text, but it may not be the right one
  late var _host = pageFor(widget.link).host;
  var _status = 'Opening the page…';
  late final _button = widget.save ? 'Save this page' : 'Read this page';

  @override
  void initState() {
    super.initState();
    _page = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(
        NavigationDelegate(
          // Pages may try to open their own app instead.
          onNavigationRequest: (request) =>
              const [
                'http',
                'https',
                'about',
              ].contains(Uri.tryParse(request.url)?.scheme)
              ? NavigationDecision.navigate
              : NavigationDecision.prevent,
          onPageStarted: (_) {
            _asked = false;
            _failed = false;
          },
          // It also finishes when the page did not open.
          onPageFinished: (_) {
            if (!_failed) _watch(10);
          },
          // A link may lead to another site.
          onUrlChange: (change) {
            final host = Uri.tryParse(change.url ?? '')?.host ?? '';
            if (host.isNotEmpty && mounted) setState(() => _host = host);
          },
          onWebResourceError: (error) {
            if (error.isForMainFrame ?? false) {
              _failed = true;
              _timer?.cancel();
              _show('The page did not open: ${error.description}');
            }
          },
        ),
      )
      ..loadRequest(pageFor(widget.link));
    _watch(30, 'Opening the page…'); // some pages never finish
  }

  @override
  void dispose() {
    _timer?.cancel();
    // Otherwise the page may go on for a while.
    _page.loadRequest(Uri.parse('about:blank')).ignore();
    super.dispose();
  }

  void _show(String status) {
    if (mounted) setState(() => _status = status);
  }

  /// Looks for the text every second, for a number of [seconds].
  void _watch(int seconds, [String status = 'Looking for the text…']) {
    if (_done || !mounted) return;
    _timer?.cancel();
    _unsure = false;
    _attempts = 0;
    _show(status);
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (++_attempts > seconds) {
        timer.cancel();
        _show(
          _unsure
              ? 'If this is the right page, tap $_button.'
              : 'No text found yet. Log in or open it, then tap $_button.',
        );
      } else {
        _extract();
      }
    });
  }

  Future<void> _extract() async {
    if (_extracting) return; // a long page takes a while
    _extracting = true;
    try {
      final script = await _script;
      if (!mounted) return;
      // A message channel would also be open to the advertisements in a page.
      final found = await _page
          .runJavaScriptReturningResult(script)
          .timeout(const Duration(seconds: 10));
      if (pageText(found) case (:final sure, :final text)) {
        _receive(sure, text);
      }
    } on PageTooLong {
      _timer?.cancel();
      _show('This page is too long to read.');
    } on PlatformException {
      // The page was changing; the next attempt may work.
    } on FormatException {
      // There is no page yet.
    } on TimeoutException {
      if (_asked) _show('This page is too busy. Try again in a moment.');
    } finally {
      _extracting = false;
    }
  }

  void _receive(bool sure, String text) {
    if (!mounted || _done) return;
    if (!sure && !_asked) {
      _unsure = text.length > 200;
      return;
    }
    if (text.trim().isEmpty) {
      if (_asked) _show('There is no text on this page.');
      return;
    }
    _done = true; // a second result would close the app's own screen too
    _timer?.cancel();
    Navigator.of(context).pop(text);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: SiteName(_host)),
    body: SafeArea(
      child: Column(
        children: [
          Padding(padding: const EdgeInsets.all(8), child: Text(_status)),
          Expanded(child: WebViewWidget(controller: _page)),
        ],
      ),
    ),
    floatingActionButton: FloatingActionButton.extended(
      onPressed: () {
        _asked = true;
        _extract();
      },
      icon: Icon(widget.save ? Icons.download : Icons.volume_up),
      label: Text(_button),
    ),
  );
}
