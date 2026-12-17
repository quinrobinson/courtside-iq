// The profile stays mounted under Game Detail, so a game removed there must
// reach it through gamesRevision or the Games tab keeps listing it.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:courtside_i_q/courtside_iq/design/ci_theme.dart';
import 'package:courtside_i_q/courtside_iq/player_averages.dart';
import 'package:courtside_i_q/courtside_iq/players_list_builder.dart';
import 'package:courtside_i_q/features/games/games_revision.dart';
import 'package:courtside_i_q/features/home/widgets/game_feed_row.dart';
import 'package:courtside_i_q/features/players/player_profile_page.dart';
import 'package:courtside_i_q/features/players/players_repository.dart';

class _CountingRepo implements PlayersRepository {
  int gameLoads = 0;
  int rowLoads = 0;

  @override
  Future<List<PlayerListEntry>> load() async => const [];

  @override
  Future<List<AveragesGameRow>> loadGameRows(String playerId) async {
    rowLoads++;
    return const [];
  }

  @override
  Future<List<GameFeedEntry>> loadGames(String playerId) async {
    gameLoads++;
    return const [];
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('reloads its games and averages when the games change',
      (tester) async {
    final repo = _CountingRepo();
    await tester.pumpWidget(MaterialApp(
      theme: CiTheme.base(),
      home: PlayerProfilePage(playerId: 'p1', repository: repo),
    ));
    await tester.pump();
    expect(repo.gameLoads, 1);
    expect(repo.rowLoads, 1);

    notifyGamesChanged();
    await tester.pump();
    expect(repo.gameLoads, 2, reason: 'a deleted game must leave the list');
    expect(repo.rowLoads, 2, reason: 'averages are built from the same games');
  });

  testWidgets('stops listening once it is gone', (tester) async {
    final repo = _CountingRepo();
    await tester.pumpWidget(MaterialApp(
      theme: CiTheme.base(),
      home: PlayerProfilePage(playerId: 'p1', repository: repo),
    ));
    await tester.pump();
    await tester.pumpWidget(const SizedBox());

    notifyGamesChanged();
    await tester.pump();
    expect(repo.gameLoads, 1);
  });
}
