import 'package:flutter/material.dart';

import '../wrapped/wrapped_text.dart' show mona;

/// The name of the app as its logo: "Brew" in the accent colour, "ari" in the text one.
class Wordmark extends StatelessWidget {
  const Wordmark({super.key, required this.size});

  final double size;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Text.rich(
      TextSpan(children: [
        TextSpan(text: 'Brew', style: TextStyle(color: scheme.primary)),
        const TextSpan(text: 'ari'),
      ]),
      style: mona(size, 800, spacing: -.042, height: 1, color: scheme.onSurface),
    );
  }
}
