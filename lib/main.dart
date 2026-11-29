import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'firebase_options.dart';
import 'models.dart';
import 'repository.dart';
import 'ui/employee_screens.dart';
import 'ui/common.dart';
import 'ui/manager_screens.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  Object? setupError;
  try {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
  } catch (e) {
    setupError = e;
  }
  runApp(AttendanceApp(setupError: setupError));
}

class AttendanceApp extends StatelessWidget {
  const AttendanceApp({super.key, this.setupError});

  final Object? setupError;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Attendance',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        // `fidelity` keeps the primary colour close to the brand indigo
        // instead of the default muted tone.
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF3949AB),
          dynamicSchemeVariant: DynamicSchemeVariant.fidelity,
        ),
        appBarTheme: AppBarTheme(
          centerTitle: true,
          // Keep the bar's colour when content scrolls under it; show a
          // soft shadow instead of the default grey tint.
          surfaceTintColor: Colors.transparent,
          scrolledUnderElevation: 3,
          shadowColor: Colors.black.withValues(alpha: 0.25),
          titleTextStyle: const TextStyle(
            fontSize: 19,
            fontWeight: FontWeight.w600,
            color: Colors.black87,
          ),
        ),
        floatingActionButtonTheme: const FloatingActionButtonThemeData(
          backgroundColor: Color(0xFF3949AB),
          foregroundColor: Colors.white,
          extendedTextStyle: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w600,
          ),
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            minimumSize: const Size.fromHeight(50),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
            textStyle: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        inputDecorationTheme: const InputDecorationTheme(isDense: true),
        snackBarTheme: SnackBarThemeData(
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
      home: setupError != null
          ? _MessageScreen(
              icon: Icons.cloud_off,
              message: 'Firebase is not set up yet.\n\n$setupError',
            )
          : const AuthGate(),
    );
  }
}

/// Signs in anonymously, asks for a name on first launch, then routes to the
/// employee or manager home based on `users/{uid}.role`.
class AuthGate extends StatefulWidget {
  const AuthGate({super.key});

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  Object? _signInError;

  @override
  void initState() {
    super.initState();
    _signIn();
  }

  Future<void> _signIn() async {
    setState(() => _signInError = null);
    if (FirebaseAuth.instance.currentUser != null) return;
    try {
      await FirebaseAuth.instance.signInAnonymously();
    } catch (e) {
      if (mounted) setState(() => _signInError = e);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_signInError != null) {
      return _MessageScreen(
        icon: Icons.wifi_off,
        message:
            'Could not sign in. Check your internet connection.\n\n'
            '$_signInError',
        onRetry: _signIn,
      );
    }
    return StreamBuilder<User?>(
      stream: FirebaseAuth.instance.authStateChanges(),
      builder: (context, authSnap) {
        final authUser = authSnap.data;
        if (authUser == null) return const _Loading();
        return StreamBuilder<AppUser?>(
          stream: Repository.instance.watchUser(authUser.uid),
          builder: (context, snap) {
            if (snap.hasError) {
              return _MessageScreen(
                icon: Icons.error_outline,
                message: '${snap.error}',
              );
            }
            if (snap.connectionState == ConnectionState.waiting) {
              return const _Loading();
            }
            final user = snap.data;
            if (user == null) return NameScreen(uid: authUser.uid);
            return user.isManager
                ? TeamAttendanceScreen(manager: user)
                : MyAttendanceScreen(user: user);
          },
        );
      },
    );
  }
}

class NameScreen extends StatefulWidget {
  const NameScreen({super.key, required this.uid});

  final String uid;

  @override
  State<NameScreen> createState() => _NameScreenState();
}

class _NameScreenState extends State<NameScreen> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _continue() {
    final name = _controller.text.trim();
    if (name.isEmpty) return;
    Repository.instance.createUser(widget.uid, name).catchError((Object e) {
      if (mounted) showSnack(context, 'Could not save name: $e');
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final canContinue = _controller.text.trim().isNotEmpty;

    final form = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Please enter your name',
          style: theme.textTheme.headlineSmall?.copyWith(
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 20),
        TextField(
          controller: _controller,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          textInputAction: TextInputAction.done,
          cursorColor: scheme.primary,
          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w500),
          decoration: InputDecoration(
            hintText: 'e.g. Rahul Sharma',
            hintStyle: TextStyle(
              color: scheme.onSurfaceVariant.withValues(alpha: 0.7),
              fontWeight: FontWeight.normal,
            ),
            filled: true,
            fillColor: Colors.white,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 12,
              vertical: 18,
            ),
            prefixIcon: Padding(
              padding: const EdgeInsets.only(left: 10, right: 8),
              child: Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: scheme.primary.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  Icons.person_rounded,
                  size: 20,
                  color: scheme.primary,
                ),
              ),
            ),
            prefixIconConstraints: const BoxConstraints(
              minWidth: 52,
              minHeight: 34,
            ),
            suffixIcon: canContinue
                ? Icon(Icons.check_circle_rounded, color: Colors.green.shade600)
                : null,
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide(color: scheme.outlineVariant, width: 1.2),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide(color: scheme.primary, width: 1.6),
            ),
          ),
          onChanged: (_) => setState(() {}),
          onSubmitted: (_) => _continue(),
        ),
        const SizedBox(height: 16),
        FilledButton.icon(
          iconAlignment: IconAlignment.end,
          icon: const Icon(Icons.arrow_forward),
          label: const Text('Get started'),
          onPressed: canContinue ? _continue : null,
        ),
      ],
    );

    if (isWide(context)) {
      // Tablet: title and a floating card, centred.
      return BrandBackground(
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 480),
                child: Column(
                  children: [
                    const BrandTitle(),
                    const SizedBox(height: 28),
                    Container(
                      padding: const EdgeInsets.all(28),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(28),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.25),
                            blurRadius: 30,
                            offset: const Offset(0, 12),
                          ),
                        ],
                      ),
                      child: form,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    // Phone: title on the gradient, form in a sheet anchored to the bottom.
    return BrandBackground(
      child: SafeArea(
        bottom: false,
        child: LayoutBuilder(
          builder: (context, constraints) => SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: constraints.maxHeight),
              child: IntrinsicHeight(
                child: Column(
                  children: [
                    const Padding(
                      padding: EdgeInsets.fromLTRB(24, 32, 24, 28),
                      child: BrandTitle(),
                    ),
                    Expanded(
                      child: Container(
                        width: double.infinity,
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: const BorderRadius.vertical(
                            top: Radius.circular(28),
                          ),
                        ),
                        padding: EdgeInsets.fromLTRB(
                          24,
                          28,
                          24,
                          24 + MediaQuery.paddingOf(context).bottom,
                        ),
                        child: Align(
                          alignment: Alignment.topCenter,
                          child: form,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Indigo gradient full-screen background used by the welcome and loading
/// screens.
class BrandBackground extends StatelessWidget {
  const BrandBackground({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        // Shows behind the keyboard's accessory bar on iPad.
        backgroundColor: Color.lerp(primary, Colors.black, 0.35),
        body: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [primary, Color.lerp(primary, Colors.black, 0.35)!],
            ),
          ),
          child: SizedBox.expand(child: child),
        ),
      ),
    );
  }
}

/// App badge, name and tagline in white.
class BrandTitle extends StatelessWidget {
  const BrandTitle({super.key});

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    return Column(
      children: [
        Container(
          width: 76,
          height: 76,
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(22),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.2),
                blurRadius: 16,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Icon(Icons.fingerprint_rounded, size: 40, color: primary),
        ),
        const SizedBox(height: 16),
        const Text(
          'Attendance',
          style: TextStyle(
            color: Colors.white,
            fontSize: 28,
            fontWeight: FontWeight.bold,
            letterSpacing: 0.3,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          'Check in. Check out. Done.',
          style: TextStyle(
            color: Colors.white.withValues(alpha: 0.8),
            fontSize: 15,
          ),
        ),
      ],
    );
  }
}

class _Loading extends StatelessWidget {
  const _Loading();

  @override
  Widget build(BuildContext context) => const BrandBackground(
    child: Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        BrandTitle(),
        SizedBox(height: 32),
        SizedBox(
          width: 28,
          height: 28,
          child: CircularProgressIndicator(color: Colors.white, strokeWidth: 3),
        ),
      ],
    ),
  );
}

class _MessageScreen extends StatelessWidget {
  const _MessageScreen({
    required this.icon,
    required this.message,
    this.onRetry,
  });

  final IconData icon;
  final String message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 56),
            const SizedBox(height: 16),
            Text(message, textAlign: TextAlign.center),
            if (onRetry != null) ...[
              const SizedBox(height: 16),
              FilledButton(onPressed: onRetry, child: const Text('Retry')),
            ],
          ],
        ),
      ),
    ),
  );
}
