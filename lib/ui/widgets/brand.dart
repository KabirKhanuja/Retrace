import 'package:flutter/material.dart';

import '../../theme/tokens.dart';

/// App icon and the Retrace wordmark.
class RetraceBrand extends StatelessWidget {
  const RetraceBrand({super.key, this.size = 20});
  final double size;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Retrace',
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(size * 0.32),
            child: Image.asset('assets/icon/icon.png', width: size * 1.35, height: size * 1.35, filterQuality: FilterQuality.medium),
          ),
          SizedBox(width: size * 0.4),
          Text('Retrace', style: Txt.s(size, w: 760, h: 1, ls: -0.4, c: Hue.of(context).ink)),
        ],
      ),
    );
  }
}
