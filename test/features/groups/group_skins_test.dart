// The groups pages in the studio skins and Klassisk at a phone's and a
// desktop's width: explore and my groups as panels with glyph tiles and
// member counts, the group page's header on a panel and its posts on
// panels.

import 'dart:ui' show PointerDeviceKind;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'package:priota/features/groups/group_emojis_screen.dart';
import 'package:priota/features/groups/group_frame.dart';
import 'package:priota/features/groups/group_screen.dart';
import 'package:priota/features/groups/groups_screen.dart';
import 'package:priota/features/groups/my_groups_screen.dart';
import 'package:priota/features/groups/widgets.dart';
import 'package:priota/theme/skin_widgets.dart';
import 'package:priota/ui/post_card.dart';

import '../../ui/skin_harness.dart';
import 'helpers.dart';

http.Client groupsApi({bool allSections = false}) => fakeApi([], (req, path) {
  final q = req.url.queryParameters;
  if (path == '/groups/naboer' && req.method == 'GET') {
    return ok(
      groupJson(
        status: 'active',
        members: 248,
        can: groupCan(post: true, leave: true, invite: true),
        subGroupCount: allSections ? 1 : 0,
        customEmojiCount: allSections ? 1 : 0,
      ),
    );
  }
  if (path == '/groups/naboer/posts') {
    return list([
      postJson(1, title: 'Første opslag'),
      postJson(2, title: 'Andet opslag'),
    ]);
  }
  if (allSections && path == '/groups/naboer/chat') {
    return ok({'conversationId': 42});
  }
  if (path == '/groups/naboer/members') {
    return list([
      {
        'user': userJson(2, 'Anna Andersen'),
        'role': 'member',
        'status': 'active',
      },
    ]);
  }
  if (path == '/groups' && (q['member'] == 'me' || q['sort'] != null)) {
    return list([
      groupJson(status: 'active', members: 248),
      groupJson(id: 8, slug: 'vaerksted', name: 'Byens værksted', members: 132),
      groupJson(id: 9, slug: 'spis', name: 'Fællesspisning', members: 86),
    ]);
  }
  if (path == '/group-count') return ok({'total': 3, 'withoutLocation': 0});
  return null;
});

void main() {
  setUp(setUpTestEnv);

  for (final skin in testedSkins) {
    for (final size in testedSizes) {
      final name = skinCase(skin, size);

      testWidgets('explore renders in $name', (tester) async {
        await pumpSkinned(
          tester,
          const GroupsScreen(),
          skin: skin,
          size: size,
          client: groupsApi(),
        );
        await settle(tester);
        expect(tester.takeException(), isNull);
        expect(find.byType(GroupCardView), findsWidgets);
        expect(find.textContaining('248 medlemmer'), findsOneWidget);
        expect(
          find.byType(GroupGlyph),
          skin.isClassic ? findsNothing : findsWidgets,
        );
        expect(
          find.byType(SkinPageHeading).hitTestable(),
          skin.isClassic ? findsNothing : findsOneWidget,
        );
      });

      testWidgets('my groups renders in $name', (tester) async {
        await pumpSkinned(
          tester,
          const MyGroupsScreen(),
          skin: skin,
          size: size,
          client: groupsApi(),
        );
        await settle(tester);
        expect(tester.takeException(), isNull);
        expect(find.text('Byens værksted'), findsOneWidget);
        expect(find.text('132 medlemmer'), findsOneWidget);
        final panels = find.ancestor(
          of: find.text('Byens værksted'),
          matching: find.byType(SkinPanel),
        );
        expect(panels, skin.isClassic ? findsNothing : findsOneWidget);
        expect(find.byType(Divider), findsNothing);
      });

      testWidgets('group page renders in $name', (tester) async {
        await pumpSkinned(
          tester,
          const GroupScreen(groupRef: 'naboer'),
          skin: skin,
          size: size,
          client: groupsApi(),
        );
        await settle(tester);
        expect(tester.takeException(), isNull);
        expect(find.text('Naboerne'), findsWidgets);
        // The header (cover, name, buttons) on a panel in the skins.
        final header = find.ancestor(
          of: find.textContaining('248 medlemmer').first,
          matching: find.byType(SkinPanel),
        );
        expect(header, skin.isClassic ? findsNothing : findsWidgets);
        await tester.drag(find.byType(ListView).first, const Offset(0, -500));
        await settle(tester);
        expect(tester.takeException(), isNull);
        final post = find.byType(PostCardView);
        expect(post, findsWidgets);
        expect(
          find.ancestor(of: post.first, matching: find.byType(SkinPanel)),
          skin.isClassic ? findsNothing : findsOneWidget,
        );
      });
    }

    testWidgets('group section chevrons work in ${skin.id}', (tester) async {
      final routes = <String>[];
      await pumpSkinned(
        tester,
        GroupFrame(
          slug: 'naboer',
          tab: GroupTab.discussion,
          builder: (_, _, header) => ListView(children: [header]),
        ),
        skin: skin,
        size: testedSizes.first,
        client: groupsApi(allSections: true),
        pushed: routes,
      );
      await settle(tester);

      Finder arrow(String tooltip) => find.byWidgetPredicate(
        (widget) => widget is IconButton && widget.tooltip == tooltip,
      );
      final previous = arrow('Vis forrige sektioner');
      final next = arrow('Vis næste sektioner');
      final chat = find.widgetWithText(ActionChip, 'Chat');

      Future<void> scrollToEnd() async {
        for (var i = 0; i < 8; i++) {
          if (tester.widget<IconButton>(next).onPressed == null) break;
          await tester.tap(next);
          await settle(tester);
        }
      }

      expect(tester.widget<IconButton>(previous).onPressed, isNull);
      expect(chat.hitTestable(), findsNothing);
      await scrollToEnd();
      expect(tester.widget<IconButton>(next).onPressed, isNull);
      expect(chat.hitTestable(), findsOneWidget);

      await tester.tap(previous);
      await settle(tester);
      expect(tester.widget<IconButton>(next).onPressed, isNotNull);
      expect(chat.hitTestable(), findsNothing);

      tester.view.physicalSize = const Size(1600, 900);
      await settle(tester);
      expect(previous, findsNothing);
      expect(next, findsNothing);
      expect(chat.hitTestable(), findsOneWidget);

      tester.view.physicalSize = testedSizes.first;
      await settle(tester);
      expect(chat.hitTestable(), findsNothing);
      final strip = find.byWidgetPredicate(
        (widget) =>
            widget is SingleChildScrollView &&
            widget.scrollDirection == Axis.horizontal,
      );
      await tester.drag(
        strip,
        const Offset(-150, 0),
        kind: PointerDeviceKind.mouse,
      );
      await settle(tester);
      expect(tester.widget<IconButton>(previous).onPressed, isNotNull);

      await scrollToEnd();
      await tester.tap(chat);
      await settle(tester);
      expect(routes, contains('/beskeder/42'));
    });

    testWidgets('the selected group section is visible in ${skin.id}', (
      tester,
    ) async {
      await pumpSkinned(
        tester,
        const GroupEmojisScreen(slug: 'naboer'),
        skin: skin,
        size: testedSizes.first,
        client: groupsApi(allSections: true),
      );
      await settle(tester);

      final selected = find.widgetWithText(ChoiceChip, 'Emojis').hitTestable();
      expect(tester.widget<ChoiceChip>(selected).selected, isTrue);
      expect(
        find.widgetWithText(ChoiceChip, 'Opslag').hitTestable(),
        findsNothing,
      );
    });
  }
}
