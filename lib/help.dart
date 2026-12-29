import 'package:material_ui/material_ui.dart';

/// Shows how to use the app, above all from other apps.
class HelpPage extends StatelessWidget {
  const HelpPage({required this.canSave, super.key});
  final bool canSave;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Help')),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const _Topic(
            Icons.share,
            'Listen to a web page',
            [
              'Open the page in your browser, or a post in an app such as Reddit.',
              'Tap Share. In a browser, it is often in the ⋮ menu.',
              'Choose Hearsay. If you don\'t see it, look under More.',
            ],
            after:
                'Hearsay opens the page, finds the main text and reads it. '
                'If the page asks you to log in or to accept something, do that '
                'first. Then tap Read this page.',
          ),
          const _Topic(Icons.push_pin_outlined, 'Keep Hearsay close', [
            'Tap Share in any app.',
            'Touch and hold Hearsay in the list.',
            'Tap Pin, if your phone has it. Hearsay then stays near the top.',
          ]),
          const _Topic(Icons.text_fields, 'Listen to a part of a text', [
            'Touch and hold a word, and drag to select more.',
            'Tap Read with Hearsay in the menu that appears. It may be under ⋮.',
          ], after: 'It starts in the background, so you stay where you are.'),
          const _Topic(Icons.content_paste, 'Paste something', [
            'Paste text or a link in the box on the first screen.',
            'Tap Read aloud.',
          ]),
          const _Topic(
            Icons.translate,
            'Listen in another language',
            [],
            after:
                'Choose the language of the text at the bottom of the first '
                'screen. With the wrong one, words sound strange.',
          ),
          const _Topic(
            Icons.headphones,
            'While you listen',
            [],
            after:
                'Reading goes on with the screen off or in another app. Use '
                'the notification, the lock screen or your headset to pause, '
                'skip, go back 5 seconds or stop.',
          ),
          if (canSave)
            const _Topic(
              Icons.download,
              'Listen later',
              [],
              after:
                  'Tap Save audio to make an audio file of the text in the '
                  'box, or of what you are listening to. A long text takes a '
                  'while, and you can use other apps meanwhile. Then open the '
                  'library at the top of the first screen to listen to it. It '
                  'remembers where you stopped. The files are also in the '
                  'Downloads folder of your phone.',
            ),
          const _Topic(
            Icons.lock_outline,
            'What leaves your phone',
            [],
            after:
                'Your text doesn\'t. Speech is made on the phone. Hearsay '
                'only uses the internet to download the voice once, and to '
                'open the links that you give it.',
          ),
        ],
      ),
    ),
  );
}

class _Topic extends StatelessWidget {
  const _Topic(this.icon, this.title, this.steps, {this.after});
  final IconData icon;
  final String title;
  final List<String> steps;
  final String? after;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 24),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, color: Theme.of(context).colorScheme.primary),
        const SizedBox(width: 16),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 6,
            children: [
              Semantics(
                header: true,
                child: Text(
                  title,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              for (final (i, step) in steps.indexed) Text('${i + 1}. $step'),
              if (after case final after?) Text(after),
            ],
          ),
        ),
      ],
    ),
  );
}
