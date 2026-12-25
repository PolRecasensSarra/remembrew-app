import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/providers.dart';
import '../../data/catalog/upload_queue.dart';
import '../../data/recently_viewed.dart';
import '../../domain/catalog_coffee.dart';
import '../../l10n/l10n.dart';
import '../common/widgets.dart';
import '../detail/coffee_sheet_sections.dart';
import '../detail/purchase_sheet.dart';
import '../detail/report_problem.dart';

/// A coffee of the Coffee DB, read-only. One that is already in the library
/// is replaced by its library sheet.
class CatalogCoffeeScreen extends ConsumerWidget {
  const CatalogCoffeeScreen({
    super.key,
    required this.catalogId,
    this.fromWishlist = false,
    this.onUse,
    this.barcode,
  });
  final String catalogId;

  /// The barcode of the bag being added, which no coffee has yet.
  final String? barcode;

  /// Looked at while adding a coffee, to say "it is this one": the button does
  /// that, whether or not it is in the library already.
  final VoidCallback? onUse;

  /// Opened from the Wishlist: the button says it was bought, and a coffee
  /// deleted from the Coffee DB is shown from the Wishlist's copy.
  final bool fromWishlist;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    var entry = ref.watch(catalogCoffeeProvider(catalogId));
    var gone = false;
    if (fromWishlist) {
      final stored = ref.watch(wishlistEntryProvider(catalogId));
      gone = ref.watch(catalogGoneProvider(catalogId)).value ?? false;
      // Without the coffee in the catalog copy, what the Wishlist kept.
      if (entry.hasValue && entry.value == null) entry = stored;
    }
    return entry.when(
      skipLoadingOnReload: true,
      loading: () => const Scaffold(body: Center(child: CircularProgressIndicator())),
      error: (e, _) => Scaffold(
        appBar: AppBar(),
        body: Center(child: Text('$e')),
      ),
      data: (e) => e == null
          ? Scaffold(
              appBar: AppBar(),
              body: EmptyState(icon: Icons.coffee, title: l10n.coffeeNotFound),
            )
          : _CatalogSheet(
              requestedId: catalogId,
              entry: e,
              fromWishlist: fromWishlist,
              gone: gone,
              onUse: onUse,
              barcode: barcode,
            ),
    );
  }
}

class _CatalogSheet extends ConsumerStatefulWidget {
  const _CatalogSheet({
    required this.requestedId,
    required this.entry,
    required this.fromWishlist,
    required this.gone,
    required this.onUse,
    required this.barcode,
  });
  final VoidCallback? onUse;
  final String? barcode;

  /// The id in the route; [entry] has another one when it was merged.
  final String requestedId;
  final CatalogEntry entry;
  final bool fromWishlist;

  /// Deleted from the Coffee DB.
  final bool gone;

  @override
  ConsumerState<_CatalogSheet> createState() => _CatalogSheetState();
}

class _CatalogSheetState extends ConsumerState<_CatalogSheet> {
  /// Looked for in the library, and not there.
  bool _new = false;
  bool _adding = false;

  @override
  void initState() {
    super.initState();
    if (widget.onUse == null) {
      // For Discover's "Recently viewed", also when it goes on to the library sheet.
      unawaited(ref.read(recentlyViewedProvider.notifier).add(widget.entry.id));
      _lookInLibrary();
    } else {
      _new = true;
    }
  }

  Future<void> _lookInLibrary() async {
    final repo = ref.read(repositoryProvider);
    final id =
        await repo.libraryCoffeeFor(widget.entry.id) ??
        await repo.libraryCoffeeFor(widget.requestedId);
    if (!mounted) return;
    if (id != null) {
      context.pushReplacement('/coffee/$id');
    } else {
      setState(() => _new = true);
    }
  }

  Future<void> _add() async {
    if (_adding) return;
    _adding = true;
    try {
      final code = widget.barcode;
      final id = await ref.read(repositoryProvider).addFromCatalog(widget.entry, barcode: code);
      if (!mounted) return;
      if (code != null) {
        unawaited(ref.read(uploadQueueProvider)?.request(UploadTrigger.edited));
      }
      if (mounted) context.pushReplacement('/coffee/$id?created=1');
    } finally {
      _adding = false;
    }
  }

  /// Logs the bag; only saving it adds the coffee, whose library sheet then
  /// takes this one's place.
  Future<void> _bought() async {
    int? added;
    await showPurchaseSheet(context, catalogEntry: widget.entry, onAdded: (id) => added = id);
    if (added != null && mounted) context.pushReplacement('/coffee/$added');
  }

  @override
  Widget build(BuildContext context) {
    if (!_new) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    final c = widget.entry.toCoffee();
    return Scaffold(
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.fromLTRB(20, 8, 20, 16),
        child: widget.onUse != null
            ? FilledButton(
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                onPressed: widget.onUse,
                child: Text(l10n.useThisOne),
              )
            : widget.fromWishlist
            ? FilledButton.icon(
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                onPressed: _bought,
                icon: const Icon(Icons.shopping_bag_outlined),
                label: Text(l10n.iBoughtIt),
              )
            : FilledButton(
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                onPressed: _add,
                child: Text(l10n.addToLibrary),
              ),
      ),
      body: CustomScrollView(
        slivers: [
          // Same readable buttons on any photo as the library sheet.
          IconButtonTheme(
            data: IconButtonThemeData(style: heroActionStyle(Theme.of(context).colorScheme)),
            child: SliverAppBar(
              pinned: true,
              expandedHeight: 300,
              actionsPadding: const EdgeInsets.only(right: 8),
              // Its "View" would leave the form being filled in.
              actions: [if (widget.onUse == null) _WishlistButton(entry: widget.entry)],
              flexibleSpace: FlexibleSpaceBar(background: CoffeeHeroImage(coffee: c)),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
            sliver: SliverList.list(
              children: [
                CoffeeSheetHeader(
                  coffee: c,
                  verified: widget.gone ? null : widget.entry.coffee.verified,
                  note: widget.gone ? l10n.goneFromCatalog : null,
                  // It would leave the form being filled in.
                  compareKey: widget.onUse == null ? widget.entry.id : null,
                ),
                CoffeeSheetBody(coffee: c, emptyOriginMessage: l10n.noOriginDetails),
                CoffeeDetailsSection(coffee: c),
                if (!widget.gone) ReportProblemLink(coffeeId: widget.entry.id),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Puts the coffee on the wishlist, or takes it off.
class _WishlistButton extends ConsumerWidget {
  const _WishlistButton({required this.entry});
  final CatalogEntry entry;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final on = ref.watch(isCatalogWishlistedProvider(entry.id)).value ?? false;
    final repo = ref.read(repositoryProvider);
    return IconButton(
      tooltip: on ? l10n.removeFromWishlist : l10n.addToWishlist,
      icon: Icon(on ? Icons.bookmark : Icons.bookmark_border),
      onPressed: () async {
        if (on) {
          final addedAt = await repo.catalogWishlistAddedAt(entry.id);
          await repo.removeCatalogFromWishlist(entry.id);
          if (!context.mounted) return;
          showAppMessage(
            context,
            l10n.removedFromWishlist,
            icon: Icons.bookmark_remove_outlined,
            actionLabel: l10n.undo,
            onAction: () => repo.addCatalogToWishlist(entry, addedAt: addedAt),
          );
        } else {
          await repo.addCatalogToWishlist(entry);
          if (!context.mounted) return;
          final router = GoRouter.of(context);
          showAppMessage(
            context,
            l10n.addedToWishlist,
            icon: Icons.bookmark_added_outlined,
            actionLabel: l10n.view,
            onAction: () => router.go('/wishlist'),
          );
        }
      },
    );
  }
}
