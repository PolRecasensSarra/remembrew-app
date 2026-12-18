import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The tabs of the bottom bar, in order. Their index is the branch of the
/// router's shell.
enum AppTab { coffees, discover, wishlist, recipes, you }

/// Tapping the tab already on screen: each tap bumps [count], and the screen
/// of [tab] scrolls its list back to the top.
typedef TabReselect = ({AppTab tab, int count});

class TabReselectNotifier extends Notifier<TabReselect?> {
  @override
  TabReselect? build() => null;

  void reselect(AppTab tab) => state = (tab: tab, count: (state?.count ?? 0) + 1);
}

final tabReselectProvider =
    NotifierProvider<TabReselectNotifier, TabReselect?>(TabReselectNotifier.new);

/// Scrolls [controller] back to the top when [tab] is tapped again. Call it
/// from the build method of the tab's screen.
void scrollToTopOnReselect(WidgetRef ref, AppTab tab, ScrollController controller) {
  ref.listen(tabReselectProvider, (_, next) {
    if (next?.tab != tab || !controller.hasClients) return;
    controller.animateTo(0,
        duration: const Duration(milliseconds: 350), curve: Curves.easeOutCubic);
  });
}
