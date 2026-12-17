// Reference lists - local-first LF7
//
// These used to be fetched from Supabase (`player_positions_list`,
// `event_types_list`) every time a picker opened. They are fixed product
// vocabulary, not user data, so the local-first app ships them in code.
//
// Copied from PROD on 2026-12-14 (read-only query); TEST held identical rows.
// Ids are kept because they fix the display order (id 4 was deleted on the
// server long ago, so the gap is real, not a typo).
//
// Pure Dart: no Flutter, no Supabase.

/// Player positions in picker order. `name` is the stored value
/// (`players.player_position`) and the shown label: they have always matched.
const List<({int id, String name})> kPlayerPositions = [
  (id: 1, name: 'Guard'),
  (id: 2, name: 'Forward'),
  (id: 3, name: 'Center'),
  (id: 5, name: 'Combo Guard'),
  (id: 6, name: 'Point Forward'),
  (id: 7, name: 'Stretch 4'),
];

/// Position names in picker order: what the pickers actually render.
List<String> get kPlayerPositionNames =>
    [for (final p in kPlayerPositions) p.name];

/// Event types as stored in `game_events.event_type`. What a parent reads is
/// `EventType.label` in `event_types.dart`; this list only exists so the
/// stored vocabulary has one source.
const List<({int id, String name})> kStoredEventTypes = [
  (id: 1, name: 'Short-Term'),
  (id: 2, name: 'Long-Term'),
];
