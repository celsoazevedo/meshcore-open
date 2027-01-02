import 'package:flutter/widgets.dart';

/// False while the app is in the background, or [context] is under another
/// page or on a hidden tab. A dialog or sheet over it doesn't count.
bool isOnScreen(BuildContext context) =>
    WidgetsBinding.instance.framesEnabled &&
    TickerMode.valuesOf(context).enabled;
