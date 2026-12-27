import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter/webview_flutter.dart';

/// Opens a page as a browser would, and returns its main text once it's there.
/// The page stays visible, so that you can log in or close a notice.
class PageReader extends StatefulWidget {
  const PageReader(this.link, {super.key});
  final Uri link;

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
  var _status = 'Opening the page…';

  @override
  void initState() {
    super.initState();
    _page = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..addJavaScriptChannel('Hearsay', onMessageReceived: _receive)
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
          onPageFinished: (_) => _watch(),
          onWebResourceError: (error) {
            if (error.isForMainFrame ?? false) {
              _show('The page did not open: ${error.description}');
            }
          },
        ),
      )
      ..loadRequest(widget.link);
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _show(String status) {
    if (mounted) setState(() => _status = status);
  }

  void _watch() {
    _timer?.cancel();
    _attempts = 0;
    _show('Looking for the text…');
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (++_attempts > 10) {
        timer.cancel();
        _show('No text found yet. Log in or open it, then tap Read this page.');
      } else {
        _extract();
      }
    });
  }

  Future<void> _extract() async {
    try {
      final script = await _script;
      if (mounted) await _page.runJavaScript(script);
    } on PlatformException {
      // The page was changing; the next attempt may work.
    }
  }

  void _receive(JavaScriptMessage message) {
    if (!mounted) return;
    final Object? found;
    try {
      found = jsonDecode(message.message);
    } on FormatException {
      return;
    }
    if (found case {'sure': bool sure, 'text': String text}) {
      if (text.trim().isEmpty || !(sure || _asked)) return;
      _timer?.cancel();
      Navigator.of(context).pop(text);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.link.host)),
    body: Column(
      children: [
        Padding(padding: const EdgeInsets.all(8), child: Text(_status)),
        Expanded(child: WebViewWidget(controller: _page)),
      ],
    ),
    floatingActionButton: FloatingActionButton.extended(
      onPressed: () {
        _asked = true;
        _extract();
      },
      icon: const Icon(Icons.volume_up),
      label: const Text('Read this page'),
    ),
  );
}
