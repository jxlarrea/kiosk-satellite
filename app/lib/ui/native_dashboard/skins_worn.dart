import 'dart:async';

import 'dashboard_skins.dart';
import 'skin_material.dart';
import 'wood_material.dart';

/// The skins the dashboards on the kiosk are drawn in right now. A
/// dashboard can wear a skin of its own, so several can be worn at once:
/// the start dashboard's, the one of a dashboard opened over it, the
/// Native Dashboard screensaver's and the one the remote admin's editor
/// draws a picture in.
///
/// What a skin keeps in memory to draw fast (a plugin skin's decoded images
/// and baked card shadows, Wood's boards) stays only while a screen wears
/// it. Once the last one is gone it is let go, and what another skin worn
/// keeps is left alone, so the dashboard still on screen draws its next
/// frame from what it already has.
class SkinsWorn {
  final _count = <String, int>{};
  bool _sweeping = false;

  /// The skins worn, by the Skin setting's value.
  Set<String> get ids => {..._count.keys};

  /// A screen starts drawing in [id].
  void wear(String id) {
    _count[id] = (_count[id] ?? 0) + 1;
    _budget();
  }

  /// A screen that drew in [id] stops. What the skin kept goes after the
  /// work at hand, so a screen that takes its place in the same frame
  /// finds it all there.
  void shed(String id) {
    final left = (_count[id] ?? 0) - 1;
    if (left > 0) {
      _count[id] = left;
      return;
    }
    _count.remove(id);
    _budget();
    sweep();
  }

  /// Lets go of what the skins no longer worn keep, once the work at hand
  /// is done.
  void sweep() {
    if (_sweeping) return;
    _sweeping = true;
    scheduleMicrotask(() {
      _sweeping = false;
      release();
    });
  }

  /// Lets go of what the skins no longer worn keep.
  void release() {
    final worn = ids;
    if (!worn.contains('wood')) woodBoards.forget();
    SkinMaterialPainter.forgetBakesExcept(worn);
    forgetSkinImagesExcept(worn);
  }

  /// The baked shadows of each plugin skin worn get room of their own, so
  /// two dashboards in two skins do not push each other's out and bake
  /// them again each time one takes the screen.
  void _budget() {
    SkinMaterialPainter.skins = _count.keys
        .where(isPluginDashboardSkin)
        .length
        .clamp(1, maxSkinsBudgeted);
  }
}

/// The most plugin skins the baked shadows get room for at once: the start
/// dashboard's, an opened dashboard's and the screensaver's.
const maxSkinsBudgeted = 3;

final skinsWorn = SkinsWorn();
