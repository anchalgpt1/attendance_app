import 'package:attendance_app/models.dart';
import 'package:attendance_app/ui/complete_registration_screen.dart';
import 'package:attendance_app/ui/home_screen.dart';
import 'package:attendance_app/ui/register_user_screen.dart';
import 'package:attendance_app/ui/sites_screens.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

const supervisor = AppUser(uid: 'u1', name: 'Sup Visor', role: 'supervisor');
const manager = AppUser(uid: 'u2', name: 'Man Ager', role: 'manager');

void main() {
  testWidgets('supervisor sees Register user and Mark attendance', (t) async {
    await pumpApp(t, const HomeScreen(user: supervisor));
    expect(find.text('Sup Visor'), findsOneWidget);
    expect(find.text('Register user'), findsOneWidget);
    expect(find.text('Mark attendance'), findsOneWidget);
    expect(find.text('View attendance'), findsNothing);
  });

  testWidgets('manager sees Register user and View attendance', (t) async {
    await pumpApp(t, const HomeScreen(user: manager));
    expect(find.text('Man Ager'), findsOneWidget);
    expect(find.text('Register user'), findsOneWidget);
    expect(find.text('View attendance'), findsOneWidget);
    expect(find.text('Mark attendance'), findsNothing);
  });

  testWidgets('manager Register user opens RegisterUserScreen', (t) async {
    await pumpApp(t, const HomeScreen(user: manager));
    await t.tap(find.text('Register user'));
    await t.pumpAndSettle();
    expect(find.byType(RegisterUserScreen), findsOneWidget);
    expect(find.byType(CompleteRegistrationScreen), findsNothing);
  });

  testWidgets('supervisor Register user opens CompleteRegistrationScreen', (
    t,
  ) async {
    await pumpApp(t, const HomeScreen(user: supervisor));
    await t.tap(find.text('Register user'));
    await t.pumpAndSettle();
    expect(find.byType(CompleteRegistrationScreen), findsOneWidget);
    expect(find.byType(RegisterUserScreen), findsNothing);
  });

  testWidgets('Mark attendance opens SitesScreen', (t) async {
    await pumpApp(t, const HomeScreen(user: supervisor));
    await t.tap(find.text('Mark attendance'));
    await t.pumpAndSettle();
    expect(find.byType(SitesScreen), findsOneWidget);
  });

  testWidgets('View attendance opens SitesScreen', (t) async {
    await pumpApp(t, const HomeScreen(user: manager));
    await t.tap(find.text('View attendance'));
    await t.pumpAndSettle();
    expect(find.byType(SitesScreen), findsOneWidget);
  });
}
