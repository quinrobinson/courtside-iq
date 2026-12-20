// Shared by the copy-down and move-to-phone tests: a fake Supabase and one
// family's rows, shaped the way Supabase returns them (user_id on owner tables,
// jsonb as maps, booleans, timestamptz with microseconds and +00:00), plus
// another account's rows that must never come across.

import 'package:courtside_i_q/courtside_iq/local_store/row_source.dart';

/// Answers eq and in filters over in-memory tables, like PostgREST with RLS
/// already applied would for one account (plus another account's rows, to
/// prove they are filtered out by user_id).
class FakeSupabase extends RowSource {
  FakeSupabase(this.tables, {this.failOn});
  final Map<String, List<Map<String, dynamic>>> tables;
  final String? failOn;
  final List<RowQuery> queries = [];

  @override
  bool get isLocal => false;

  @override
  Future<List<Map<String, dynamic>>> select(RowQuery q) async {
    queries.add(q);
    if (q.table == failOn) throw Exception('network blip');
    return [
      for (final r in tables[q.table] ?? const <Map<String, dynamic>>[])
        if (q.eq.entries.every((e) => r[e.key] == e.value) &&
            (q.inColumn == null || q.inValues.contains(r[q.inColumn])))
          Map<String, dynamic>.from(r),
    ];
  }
}

String ts(int day, [int micros = 123456]) =>
    '2026-03-${day.toString().padLeft(2, '0')}T18:00:00.$micros+00:00';

Map<String, List<Map<String, dynamic>>> copyDownServer() => {
  'players': [
    {
      'id': 'maya',
      'user_id': 'me',
      'created_at': ts(1),
      'first_name': 'Maya',
      'last_name': 'Lee',
      'player_position': 'Guard',
      'team_name': null,
      'player_profile_pic': 'https://x/storage/v1/object/public/p/a.jpg',
      'birth_date': '2014-05-01',
    },
    {
      'id': 'stranger',
      'user_id': 'someone-else',
      'created_at': ts(1),
      'first_name': 'Not Mine',
      'player_position': 'Guard',
    },
  ],
  'games': [
    for (var i = 1; i <= 5; i++)
      {
        'id': 'g$i',
        'user_id': 'me',
        'player_id': 'maya',
        'created_at': ts(i),
        'opponent_team': 'Opp $i',
        'game_live': i == 5,
        'started_at': ts(i, 0),
        'ended_at': null,
      },
    {
      'id': 'theirs',
      'user_id': 'someone-else',
      'player_id': 'stranger',
      'created_at': ts(1),
      'game_live': false,
    },
  ],
  'player_game_stats': [
    for (var i = 1; i <= 5; i++)
      {
        'id': 's$i',
        'game_id': 'g$i',
        'player_id': 'maya',
        'points': 10 + i,
        'fg_attempt': 8,
        'game_insights': i == 1
            ? {'text': 'Strong finish', 'highlight_metric': 'ppsa'}
            : null,
      },
  ],
  'stat_events': [
    {
      'id': 'e1',
      'game_id': 'g1',
      'player_id': 'maya',
      'event_type': 'two_made',
      'sequence_no': 1,
      'recorded_at': ts(1),
      'source': 'parent_tap',
      'status': 'confirmed',
      'attributes': {'zone': 'paint'},
      'clip_ref': null,
      'merged_into': null,
      'created_at': ts(1),
    },
  ],
  'player_teams': [
    {'id': 7, 'player_id': 'maya', 'team_name': 'Comets', 'user_id': 'me'},
  ],
  'game_events': [
    {
      'id': 9,
      'player_id': 'maya',
      'event_name': 'Spring Classic',
      'event_type': 'Short-Term',
      'user_id': 'me',
    },
  ],
  'player_development_insights': [
    {
      'id': 'i1',
      'player_id': 'maya',
      'generated_at_game_id': 'g5',
      'games_included_count': 5,
      'insight_json': {'headline': 'Maya is sharing the ball more'},
      'model': 'claude',
      'prompt_version': 'v2',
      'created_at': ts(5),
    },
  ],
  'player_trend_snapshots': [
    {
      'id': 't1',
      'player_id': 'maya',
      'as_of_game_id': 'g5',
      'games_in_window': 5,
      'rolling_ppsa': 1.1,
      'rolling_points_per_game': 13.0,
      'rolling_assists_per_game': 0,
      'rolling_disrupt_score': 0,
      'trend_direction_ppsa': 'stable',
      'created_at': ts(5),
    },
  ],
};
