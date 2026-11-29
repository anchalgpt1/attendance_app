import 'package:attendance_app/models.dart';
import 'package:attendance_app/ui/sites_screens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

const user = AppUser(uid: 'u1', name: 'Sup', role: 'supervisor');

Future<void> enterFields(WidgetTester t, List<String> v) async {
  final f = find.byType(TextField);
  for (var i = 0; i < 3; i++) {
    await t.enterText(f.at(i), v[i]);
  }
  await t.pump();
}

void main() {
  testWidgets('empty state', (t) async {
    await pumpApp(t, const SitesScreen(user: user));
    expect(find.text('No sites yet'), findsOneWidget);
    expect(find.text('Register a new site'), findsOneWidget);
  });

  testWidgets('list row', (t) async {
    final fake = await pumpApp(t, const SitesScreen(user: user));
    await t.runAsync(() async {
      await fake.collection('ATTENDANCE_sites').add({
        'name': 'Lodha Park',
        'quotationNumber': 'Q-1042',
        'city': 'Mumbai',
      });
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await t.pump();
    expect(find.text('Lodha Park'), findsOneWidget);
    expect(find.textContaining('Q-1042'), findsOneWidget);
  });

  testWidgets('app bar add action', (t) async {
    await pumpApp(t, const SitesScreen(user: user));
    await t.tap(find.byTooltip('Register site'));
    await t.pumpAndSettle();
    expect(find.byType(RegisterSiteScreen), findsOneWidget);
  });

  testWidgets('submit disabled for blanks', (t) async {
    await pumpApp(t, const RegisterSiteScreen(user: user));
    await enterFields(t, ['  ', 'Q-1', 'Pune']);
    final b = t.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Submit'),
    );
    expect(b.onPressed, isNull);
  });

  testWidgets('submit saves trimmed and returns', (t) async {
    final fake = await pumpApp(t, const SitesScreen(user: user));
    await t.tap(find.byTooltip('Register site'));
    await t.pumpAndSettle();
    await enterFields(t, [' Lodha Park ', 'Q-1042', 'Mumbai']);
    await t.tap(find.widgetWithText(FilledButton, 'Submit'));
    await t.pumpAndSettle();
    final docs = await t.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 50));
      return (await fake.collection('ATTENDANCE_sites').get()).docs;
    });
    await t.pump();
    expect(find.byType(SitesScreen), findsOneWidget);
    expect(find.text('Lodha Park'), findsOneWidget);
    expect(docs!.single['name'], 'Lodha Park');
    expect(docs.single['createdByUid'], 'u1');
  });
}
