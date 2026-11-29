// The tests of the goal layer: the YAML subset (flow mappings), the goal
// profiles, the weight derivation and the device side storage.
//
// The tests read the **same assets the app ships with**, so they check the
// behaviour the user sees.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nutriaccess/domain/goals/goal_profiles.dart';
import 'package:nutriaccess/domain/goals/local_store.dart';
import 'package:nutriaccess/domain/goals/personal_weights.dart';
import 'package:nutriaccess/domain/goals/user_goals.dart';
import 'package:nutriaccess/domain/models/models.dart';
import 'package:nutriaccess/domain/scoring/scoring_config.dart';
import 'package:nutriaccess/domain/util/yaml_mini.dart';
import 'package:shared_preferences/shared_preferences.dart';

GoalProfiles? _profiles;
ScoringConfig? _config;

GoalProfiles profiles() => _profiles ??= GoalProfiles.parse(
      File('assets/config/goal_profiles.yaml').readAsStringSync(),
    );

ScoringConfig config() => _config ??= ScoringConfig.load(
      File('assets/config/scoring_weights.yaml').readAsStringSync(),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('the YAML subset parser reads flow mappings', () {
    test('a flow mapping with several keys is parsed', () {
      final parsed = parseYaml('a: {x: 1, y: 2.5, z: hello}\n');
      final map = parsed! as Map<String, Object?>;
      final flow = map['a']! as Map<String, Object?>;
      expect(flow['x'], 1);
      expect(flow['y'], 2.5);
      expect(flow['z'], 'hello');
    });

    test('an empty flow mapping is an empty map', () {
      final parsed = parseYaml('a: {}\n');
      final map = parsed! as Map<String, Object?>;
      expect(map['a'], isA<Map<String, Object?>>());
      expect((map['a']! as Map<String, Object?>).isEmpty, isTrue);
    });

    test('nested flow mappings are parsed', () {
      final parsed = parseYaml('a: {x: {y: 1}, z: 2}\n');
      final map = parsed! as Map<String, Object?>;
      final flow = map['a']! as Map<String, Object?>;
      final nested = flow['x']! as Map<String, Object?>;
      expect(nested['y'], 1);
      expect(flow['z'], 2);
    });

    test('a broken flow mapping is an error, never a guess', () {
      expect(() => parseYaml('a: {x: 1\n'), throwsA(isA<YamlError>()));
      expect(() => parseYaml('a: {x}\n'), throwsA(isA<YamlError>()));
    });
  });

  group('the goal configuration', () {
    test('the goal profiles are loaded and marked as provisional', () {
      final loaded = profiles();
      expect(loaded.version, 'goal-profiles-v1');
      expect(loaded.source, '暫用值・待營養師顧問核定');
      expect(loaded.baseWeightsRef, 'config/scoring_weights.yaml');
      expect(loaded.isProvisional, isTrue);
    });

    test('the eight goals of the specification are present', () {
      final loaded = profiles();
      expect(
        loaded.goalIds,
        <String>[
          'less_oil',
          'less_salt',
          'less_sugar',
          'light_taste',
          'lose_weight',
          'lose_fat',
          'high_fiber',
          'steady_glucose',
        ],
      );
      expect(loaded.goals['less_oil']!.label, '少油');
      expect(loaded.goals['less_salt']!.label, '少鹽');
      expect(loaded.goals['light_taste']!.weightDelta[Dimension.cookingMethod], 0.20);
      expect(loaded.goals['high_fiber']!.weightDelta[Dimension.fiber], 0.10);
      expect(loaded.goals['steady_glucose']!.weightDelta[Dimension.carbs], 0.10);
      expect(loaded.goals['less_salt']!.preference!.kind, GoalPreferenceKind.sodiumMg);
      expect(
        loaded.goals['less_salt']!.preference!.direction,
        GoalPreferenceDirection.lower,
      );
      expect(loaded.goals['lose_weight']!.weightDelta, isEmpty);
      expect(loaded.goals['less_sugar']!.preference, isNull);
    });

    test('an incomplete goal configuration is a hard error', () {
      expect(() => GoalProfiles.parse('version: x\n'), throwsA(isA<UnresolvedGoalProfiles>()));
      expect(
        () => GoalProfiles.parse('goals:\n  less_oil:\n    label: 少油\n'),
        throwsA(isA<UnresolvedGoalProfiles>()),
      );
      expect(
        () => GoalProfiles.parse(
          'version: v\nsource: s\nupdated_at: d\nbase_weights_ref: r\n'
          'goals:\n  less_oil:\n    label: 少油\n    description: d\n'
          '    weight_delta: {not_a_dimension: 1}\n',
        ),
        throwsA(isA<UnresolvedGoalProfiles>()),
      );
    });
  });

  group('the weight derivation', () {
    test('without a goal the derived weights are the canonical ones', () {
      final derived = PersonalWeightProfile.compose(
        base: config().weights,
        goals: const UserGoals.empty(),
        profiles: profiles(),
        now: DateTime(2026, 11, 29),
      );
      expect(derived.weights.carbs, config().weights.carbs);
      expect(derived.weights.sugar, config().weights.sugar);
      expect(derived.weights.fiber, config().weights.fiber);
      expect(derived.weights.gi, config().weights.gi);
      expect(derived.weights.cookingMethod, config().weights.cookingMethod);
      expect(derived.baseWeightsVersion, config().weights.version);
      expect(derived.goalProfilesVersion, 'goal-profiles-v1');
    });

    test('the derived weights are normalised to a sum of 1.0', () {
      final derived = PersonalWeightProfile.compose(
        base: config().weights,
        goals: const UserGoals(<String>{'less_salt'}),
        profiles: profiles(),
        now: DateTime(2026, 11, 29),
      );
      final total = <double?>[
        derived.weights.carbs,
        derived.weights.sugar,
        derived.weights.fiber,
        derived.weights.gi,
        derived.weights.cookingMethod,
      ].whereType<double>().fold<double>(0, (sum, value) => sum + value);
      expect(total, closeTo(1.0, 1e-12));
    });

    test('the source of the derived weights is the one of the spec', () {
      final derived = PersonalWeightProfile.compose(
        base: config().weights,
        goals: const UserGoals(<String>{'less_oil', 'less_salt'}),
        profiles: profiles(),
        now: DateTime(2026, 11, 29),
      );
      expect(
        derived.source,
        '個人化推導（依你的勾選：less_oil、less_salt）＋暫用值・待營養師顧問核定',
      );
      expect(derived.uiSource.contains('依你的勾選推導'), isTrue);
      expect(derived.uiSource.contains('暫用值・尚未經營養師顧問核定'), isTrue);
    });

    test('an unknown goal id changes nothing', () {
      final derived = PersonalWeightProfile.compose(
        base: config().weights,
        goals: const UserGoals(<String>{'not_a_goal'}),
        profiles: profiles(),
        now: DateTime(2026, 11, 29),
      );
      expect(derived.weights.cookingMethod, config().weights.cookingMethod);
      expect(derived.weights.version, '${config().weights.version}+goal-profiles-v1');
    });

    test('the goals can be toggled', () {
      const empty = UserGoals.empty();
      final one = empty.toggle('less_salt');
      expect(one.contains('less_salt'), isTrue);
      expect(one.toggle('less_salt').contains('less_salt'), isFalse);
    });
  });

  group('the device side storage', () {
    late PrefsLocalStore store;

    setUp(() async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      store = PrefsLocalStore(await SharedPreferences.getInstance());
    });

    test('the goals and the personal weights survive a restart', () async {
      final derived = PersonalWeightProfile.compose(
        base: config().weights,
        goals: const UserGoals(<String>{'less_salt'}),
        profiles: profiles(),
        now: DateTime(2026, 11, 29),
      );
      await store.writeGoals(const UserGoals(<String>{'less_salt'}));
      await store.writePersonalWeights(derived);

      // a new instance = the app was killed and started again
      final restarted = PrefsLocalStore(await SharedPreferences.getInstance());
      expect((await restarted.readGoals()).goalIds, <String>{'less_salt'});
      final restored = await restarted.readPersonalWeights();
      expect(restored, isNotNull);
      expect(restored!.goalIds, <String>{'less_salt'});
      expect(restored.weights.cookingMethod, derived.weights.cookingMethod);
      expect(restored.source, derived.source);
    });

    test('the favourites and the recently seen lists are stored', () async {
      await store.writeFavourites(<String>{'R001', 'R002'});
      await store.writeRecentlyViewed(<String>['R002', 'R001']);
      final restarted = PrefsLocalStore(await SharedPreferences.getInstance());
      expect(await restarted.readFavourites(), <String>{'R001', 'R002'});
      expect(await restarted.readRecentlyViewed(), <String>['R002', 'R001']);
    });

    test('clearing the data removes the four keys and nothing else', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{'other.app': 'keep'});
      final withOther = PrefsLocalStore(await SharedPreferences.getInstance());
      await withOther.writeGoals(const UserGoals(<String>{'less_salt'}));
      await withOther.writeFavourites(<String>{'R001'});
      await withOther.writeRecentlyViewed(<String>['R001']);
      await withOther.clearAll();

      expect((await withOther.readGoals()).isEmpty, isTrue);
      expect(await withOther.readPersonalWeights(), isNull);
      expect(await withOther.readFavourites(), isEmpty);
      expect(await withOther.readRecentlyViewed(), isEmpty);
      expect(
        withOther.prefs.getString('other.app'),
        'keep',
        reason: 'only the four keys of this app may be deleted',
      );
    });

    test('the key names are the ones of the spec', () {
      expect(PrefsLocalStore.goalsKey, 'nutriaccess.goals');
      expect(PrefsLocalStore.personalWeightsKey, 'nutriaccess.personal_weights');
      expect(PrefsLocalStore.favouritesKey, 'nutriaccess.favourites');
      expect(PrefsLocalStore.recentlyViewedKey, 'nutriaccess.recently_viewed');
    });
  });
}
