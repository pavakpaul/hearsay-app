import 'package:material_ui/material_ui.dart';

import 'player.dart';

/// Changes how fast speech plays.
class SpeedSlider extends StatelessWidget {
  const SpeedSlider(this.reader, {super.key});
  final Reader reader;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: reader.speed,
    builder: (context, speed, _) => MergeSemantics(
      child: Row(
        children: [
          const Text('Speed'),
          Expanded(
            child: Slider(
              min: minSpeed,
              max: maxSpeed,
              divisions: 15, // steps of 0.1
              value: speed,
              semanticFormatterCallback: (speed) =>
                  '${speed.toStringAsFixed(1)} times',
              onChanged: reader.setSpeed,
              onChangeEnd: (_) => reader.saveSettings(),
            ),
          ),
          ExcludeSemantics(child: Text('${speed.toStringAsFixed(1)}×')),
        ],
      ),
    ),
  );
}
