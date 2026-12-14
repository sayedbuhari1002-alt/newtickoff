import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Runtime palette tokens. The original Obsidian palette remains the default;
/// choosing another preset updates these tokens and Material components
/// together without changing screen layouts or saved habit/task colours.
class AppColors {
  AppColors._();

  static const String obsidian = 'obsidian_graphite_violet';
  static const kingdom='kingdom', arena='arena', command='command';
  static const String ocean = 'midnight_ocean_cyan';
  static const String porcelain = 'porcelain_sand_sage';

  static const Map<String, _Palette> _palettes = <String, _Palette>{
    kingdom: _Palette(
      background: Color(0xFFfcf4e3),
      surface: Color(0xFFf6ead3),
      surfaceRaised: Color(0xFFeedebe),
      field: Color(0xFFf6ead3),
      sheet: Color(0xFFf6ead3),
      border: Color(0xFFe2ceab),
      divider: Color(0xFFe2ceab),
      textPrimary: Color(0xFF34251d),
      textSecondary: Color(0xFF745d45),
      textHint: Color(0xFF745d45),
      primaryAccent: Color(0xFF8c3529),
      secondaryAccent: Color(0xFF7a4c23),
      accentDim: Color(0xFFf6e1c8),
      onAccent: Color(0xFFfff8e6),
      selectedSegment: Color(0xFFf6e1c8),
      switchTrackOn: Color(0xFF8c3529),
      danger: Color(0xFFb52b32),
      heatmapEmpty: Color(0xFFeedebe),
    ),
    arena: _Palette(
      background: Color(0xFFf7f9fe),
      surface: Color(0xFFedf1fa),
      surfaceRaised: Color(0xFFe2e9f7),
      field: Color(0xFFedf1fa),
      sheet: Color(0xFFedf1fa),
      border: Color(0xFFd5dfef),
      divider: Color(0xFFd5dfef),
      textPrimary: Color(0xFF132449),
      textSecondary: Color(0xFF526380),
      textHint: Color(0xFF526380),
      primaryAccent: Color(0xFF164acf),
      secondaryAccent: Color(0xFF2b5c93),
      accentDim: Color(0xFFdce8ff),
      onAccent: Color(0xFFffffff),
      selectedSegment: Color(0xFFdce8ff),
      switchTrackOn: Color(0xFF164acf),
      danger: Color(0xFFb52b32),
      heatmapEmpty: Color(0xFFe2e9f7),
    ),
    command: _Palette(
      background: Color(0xFF101b19),
      surface: Color(0xFF1e302d),
      surfaceRaised: Color(0xFF263933),
      field: Color(0xFF1e302d),
      sheet: Color(0xFF1e302d),
      border: Color(0xFF354840),
      divider: Color(0xFF354840),
      textPrimary: Color(0xFFeff5eb),
      textSecondary: Color(0xFFa7b9b3),
      textHint: Color(0xFFa7b9b3),
      primaryAccent: Color(0xFFbada89),
      secondaryAccent: Color(0xFFf3c67a),
      accentDim: Color(0xFF2e4434),
      onAccent: Color(0xFF192819),
      selectedSegment: Color(0xFF2e4434),
      switchTrackOn: Color(0xFFbada89),
      danger: Color(0xFFff8381),
      heatmapEmpty: Color(0xFF263933),
    ),
    '$kingdom/dark': _Palette(
      background: Color(0xFF251c1a),
      surface: Color(0xFF362826),
      surfaceRaised: Color(0xFF432f2a),
      field: Color(0xFF362826),
      sheet: Color(0xFF362826),
      border: Color(0xFF573d36),
      divider: Color(0xFF573d36),
      textPrimary: Color(0xFFfcf1d9),
      textSecondary: Color(0xFFceb89f),
      textHint: Color(0xFFceb89f),
      primaryAccent: Color(0xFFfcc884),
      secondaryAccent: Color(0xFFf2a088),
      accentDim: Color(0xFF4f3026),
      onAccent: Color(0xFF341f16),
      selectedSegment: Color(0xFF4f3026),
      switchTrackOn: Color(0xFFfcc884),
      danger: Color(0xFFff8381),
      heatmapEmpty: Color(0xFF432f2a),
    ),
    '$arena/dark': _Palette(
      background: Color(0xFF0a1832),
      surface: Color(0xFF1a2d52),
      surfaceRaised: Color(0xFF24365c),
      field: Color(0xFF1a2d52),
      sheet: Color(0xFF1a2d52),
      border: Color(0xFF394f75),
      divider: Color(0xFF394f75),
      textPrimary: Color(0xFFf0f4ff),
      textSecondary: Color(0xFFacbbdb),
      textHint: Color(0xFFacbbdb),
      primaryAccent: Color(0xFFd7ff78),
      secondaryAccent: Color(0xFF93beff),
      accentDim: Color(0xFF203974),
      onAccent: Color(0xFF142443),
      selectedSegment: Color(0xFF203974),
      switchTrackOn: Color(0xFFd7ff78),
      danger: Color(0xFFff8381),
      heatmapEmpty: Color(0xFF24365c),
    ),
    '$command/light': _Palette(
      background: Color(0xFFf4f6eb),
      surface: Color(0xFFe5ebdc),
      surfaceRaised: Color(0xFFdce5ce),
      field: Color(0xFFe5ebdc),
      sheet: Color(0xFFe5ebdc),
      border: Color(0xFFd0dacf),
      divider: Color(0xFFd0dacf),
      textPrimary: Color(0xFF1c312b),
      textSecondary: Color(0xFF506355),
      textHint: Color(0xFF506355),
      primaryAccent: Color(0xFF355c2f),
      secondaryAccent: Color(0xFF76532d),
      accentDim: Color(0xFFd9e9c8),
      onAccent: Color(0xFFffffff),
      selectedSegment: Color(0xFFd9e9c8),
      switchTrackOn: Color(0xFF355c2f),
      danger: Color(0xFFb52b32),
      heatmapEmpty: Color(0xFFdce5ce),
    ),
    '$obsidian/light': _Palette(
      background: Color(0xFFfaf8ff),
      surface: Color(0xFFf0edf8),
      surfaceRaised: Color(0xFFe9e5f5),
      field: Color(0xFFf0edf8),
      sheet: Color(0xFFf0edf8),
      border: Color(0xFFdfd9e9),
      divider: Color(0xFFdfd9e9),
      textPrimary: Color(0xFF282332),
      textSecondary: Color(0xFF6c627e),
      textHint: Color(0xFF6c627e),
      primaryAccent: Color(0xFF6344ac),
      secondaryAccent: Color(0xFF48598c),
      accentDim: Color(0xFFe7dcff),
      onAccent: Color(0xFFffffff),
      selectedSegment: Color(0xFFe7dcff),
      switchTrackOn: Color(0xFF6344ac),
      danger: Color(0xFFb52b32),
      heatmapEmpty: Color(0xFFe9e5f5),
    ),
    '$ocean/light': _Palette(
      background: Color(0xFFf1fbff),
      surface: Color(0xFFe1f3f7),
      surfaceRaised: Color(0xFFd4e9ed),
      field: Color(0xFFe1f3f7),
      sheet: Color(0xFFe1f3f7),
      border: Color(0xFFbbdde6),
      divider: Color(0xFFbbdde6),
      textPrimary: Color(0xFF152e39),
      textSecondary: Color(0xFF475f72),
      textHint: Color(0xFF475f72),
      primaryAccent: Color(0xFF006879),
      secondaryAccent: Color(0xFF266087),
      accentDim: Color(0xFFceedf2),
      onAccent: Color(0xFFffffff),
      selectedSegment: Color(0xFFceedf2),
      switchTrackOn: Color(0xFF006879),
      danger: Color(0xFFb52b32),
      heatmapEmpty: Color(0xFFd4e9ed),
    ),
    '$porcelain/dark': _Palette(
      background: Color(0xFF202622),
      surface: Color(0xFF2a302b),
      surfaceRaised: Color(0xFF363c35),
      field: Color(0xFF2a302b),
      sheet: Color(0xFF2a302b),
      border: Color(0xFF475347),
      divider: Color(0xFF475347),
      textPrimary: Color(0xFFf2f0e8),
      textSecondary: Color(0xFFb7c4b6),
      textHint: Color(0xFFb7c4b6),
      primaryAccent: Color(0xFFabd6af),
      secondaryAccent: Color(0xFFe6ccad),
      accentDim: Color(0xFF3b5344),
      onAccent: Color(0xFF18291c),
      selectedSegment: Color(0xFF3b5344),
      switchTrackOn: Color(0xFFabd6af),
      danger: Color(0xFFff8381),
      heatmapEmpty: Color(0xFF363c35),
    ),
    obsidian: _Palette(
      background: Color(0xFF17171C), surface: Color(0xFF22212A),
      surfaceRaised: Color(0xFF2B2935), field: Color(0xFF1D1C24),
      sheet: Color(0xFF201F28), border: Color(0xFF393642),
      divider: Color(0xFF302E39), textPrimary: Color(0xFFEEEAF5),
      textSecondary: Color(0xFFA6A1B2), textHint: Color(0xFF777285),
      primaryAccent: Color(0xFFA78BFA), secondaryAccent: Color(0xFF8B9BB4),
      accentDim: Color(0xFF3B3154), onAccent: Color(0xFF201A2E),
      selectedSegment: Color(0xFF393544), switchTrackOn: Color(0xFF71638F),
      danger: Color(0xFFE53935), heatmapEmpty: Color(0xFF2B2935),
    ),
    ocean: _Palette(
      background: Color(0xFF101923), surface: Color(0xFF182633),
      surfaceRaised: Color(0xFF233746), field: Color(0xFF14212B),
      sheet: Color(0xFF16232F), border: Color(0xFF324653),
      divider: Color(0xFF293C49), textPrimary: Color(0xFFEAF6FB),
      textSecondary: Color(0xFFA5BEC7), textHint: Color(0xFF718B96),
      primaryAccent: Color(0xFF64D8E5), secondaryAccent: Color(0xFF86BBD8),
      accentDim: Color(0xFF254552), onAccent: Color(0xFF09252C),
      selectedSegment: Color(0xFF29424F), switchTrackOn: Color(0xFF397F8A),
      danger: Color(0xFFFF766F), heatmapEmpty: Color(0xFF233746),
    ),
    porcelain: _Palette(
      background: Color(0xFFF2F0E8), surface: Color(0xFFFFFFFF),
      surfaceRaised: Color(0xFFE8E6DC), field: Color(0xFFF8F7F2),
      sheet: Color(0xFFFFFFFF), border: Color(0xFFDAD7CA),
      divider: Color(0xFFEAE7DD), textPrimary: Color(0xFF272B29),
      textSecondary: Color(0xFF636D65), textHint: Color(0xFF8C968E),
      primaryAccent: Color(0xFF64856B), secondaryAccent: Color(0xFFBA9873),
      accentDim: Color(0xFFDDE9DE), onAccent: Color(0xFFFFFFFF),
      selectedSegment: Color(0xFFE6EEE5), switchTrackOn: Color(0xFFA5B9A5),
      danger: Color(0xFFC34F48), heatmapEmpty: Color(0xFFE6E7E1),
    ),
  };

  static String activeThemeId = obsidian;
  static _Palette get _p => _palettes[activeThemeId] ?? _palettes[obsidian]!;
  static bool get isLight => _p.background.computeLuminance() > .45;
  static String get family => activeThemeId.split('/').first;

  static String resolve(String preset,String mode,Brightness system) {
    final id=_palettes.containsKey(preset)&&!preset.contains('/')?preset:obsidian;
    final light=switch(mode){
      'system'=>system==Brightness.light,
      'dark'=>false,
      'light'=>true,
      _=>null,
    };
    if(light==null)return id;
    final variant='$id/${light?"light":"dark"}';
    return _palettes.containsKey(variant)?variant:id;
  }
  static void setTheme(String id) { activeThemeId = _palettes.containsKey(id) ? id : obsidian; }

  static Color get background => _p.background;
  static Color get surface => _p.surface;
  static Color get surfaceRaised => _p.surfaceRaised;
  static Color get field => _p.field;
  static Color get sheet => _p.sheet;
  static Color get border => _p.border;
  static Color get divider => _p.divider;
  static Color get textPrimary => _p.textPrimary;
  static Color get textSecondary => _p.textSecondary;
  static Color get textHint => _p.textHint;
  static Color get primaryAccent => _p.primaryAccent;
  static Color get secondaryAccent => _p.secondaryAccent;
  static Color get accentDim => _p.accentDim;
  static Color get onAccent => _p.onAccent;
  static Color get gold => primaryAccent;
  static Color get goldDim => accentDim;
  static Color get cyan => secondaryAccent;
  static Color get selectedSegment => _p.selectedSegment;
  static Color get switchTrackOn => _p.switchTrackOn;
  static Color get danger => _p.danger;
  static Color get heatmapEmpty => _p.heatmapEmpty;
  static Color get defaultHabitColor => primaryAccent;

  /// User-selected habit colours remain independent from the active theme.
  static const List<Color> habitPalette = <Color>[
    Color(0xFFA78BFA), Color(0xFFFFE0B2), Color(0xFFFFCC80),
    Color(0xFFFFA726), Color(0xFFFF7043), Color(0xFFE64A19),
    Color(0xFFD32F2F), Color(0xFFB71C1C), Color(0xFFE57373),
    Color(0xFFFFCDD2), Color(0xFFF48FB1), Color(0xFFEC407A),
    Color(0xFFD4A017), Color(0xFFFFB300), Color(0xFFFB8C00),
    Color(0xFFFF5722), Color(0xFFF44336), Color(0xFFA81818),
    Color(0xFFFF5252), Color(0xFFFF6E6E), Color(0xFFFF4081),
    Color(0xFFE91E63), Color(0xFFAB47BC), Color(0xFF7E57C2),
  ];
}

class _Palette {
  const _Palette({
    required this.background, required this.surface, required this.surfaceRaised,
    required this.field, required this.sheet, required this.border,
    required this.divider, required this.textPrimary, required this.textSecondary,
    required this.textHint, required this.primaryAccent,
    required this.secondaryAccent, required this.accentDim, required this.onAccent,
    required this.selectedSegment, required this.switchTrackOn,
    required this.danger, required this.heatmapEmpty,
  });
  final Color background, surface, surfaceRaised, field, sheet, border, divider;
  final Color textPrimary, textSecondary, textHint, primaryAccent, secondaryAccent;
  final Color accentDim, onAccent, selectedSegment, switchTrackOn, danger, heatmapEmpty;
}

extension ColorFade on Color {
  Color fade(double opacity) {
    final int alpha = math.max(0, math.min(255, (opacity * 255).round()));
    return withAlpha(alpha);
  }
}
