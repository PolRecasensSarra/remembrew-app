import 'package:flutter/material.dart';

import '../../domain/equipment.dart';

/// Icon for a type of equipment.
Widget equipmentGlyph(EquipmentType? type,
        {double? size, Color? color, IconData fallback = Icons.coffee_maker_outlined}) =>
    Icon(type?.icon ?? fallback, size: size, color: color);
