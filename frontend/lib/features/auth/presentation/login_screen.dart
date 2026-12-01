import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/l10n/locale_provider.dart';
import '../../../core/l10n/strings.dart';
import '../../../core/motion/gradient_ascii.dart';
import '../../../core/motion/motion.dart';
import '../../../core/data/inventory_provider.dart';
import '../../../core/services/app_permissions_service.dart';
import '../../../core/services/api_service.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/ui_kit.dart';

// ---------------------------------------------------------------------------
// The sign-in is the one dark screen in a light app, on purpose: it is the
// moment before the product starts, and a near-black page with a curtain of
// characters over it says "this is software, not a form" in a way the old white
// page never did. Everything below is local to this file — the rest of the app
// keeps its palette.
// ---------------------------------------------------------------------------

const Color _page = Color(0xFF07070A);
const Color _surface = Color(0xFF111116);
const Color _surfaceHi = Color(0xFF16161D);
const Color _line = Color(0x1FFFFFFF);
const Color _lineStrong = Color(0x38FFFFFF);
const Color _ink = Color(0xFFF7F8FC);
const Color _muted = Color(0x9EFFFFFF);
const Color _faint = Color(0x66FFFFFF);
const Color _accent = Color(0xFF8FBBFF);

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  bool _rememberMe = true;
  bool _isLoading = false;
  bool _showPassword = false;
  /// Which demo identity the form currently holds, so its tile can show it is
  /// the one that will be used. Null when the email is not one of ours.
  String? _selectedDemo;
  final TextEditingController _phoneCtrl = TextEditingController();
  final TextEditingController _passCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    // Pre-fill demo credentials if in demo mode to allow quick access.
    if (AppConstants.prefillDemoCredentials) {
      _phoneCtrl.text = 'demo.admin@example.com';
      _passCtrl.text = AppConstants.demoPassword;
      _selectedDemo = AppConstants.demoAccounts.containsKey(_phoneCtrl.text)
          ? _phoneCtrl.text
          : null;
    }
    // Mtumiaji akiruka onboarding, ruhusa zinaombwa hapa (kimya, bila sheet)
    // ili zisiwakatishe baadaye wakiwa kazini.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      AppPermissionsService.requestEarlyPermissions(
        context,
        showRationale: false,
      );
    });
  }

  @override
  void dispose() {
    _phoneCtrl.dispose();
    _passCtrl.dispose();
    super.dispose();
  }

  // P0: role comes from the server profile only. The client never picks
  // a role — it only hydrates the read-only projection after a successful
  // login, then routes on that server role.
  void _doLogin() async {
    setState(() => _isLoading = true);
    try {
      final user = await ApiService().login(_phoneCtrl.text, _passCtrl.text);
      if (!mounted) return;
      // The server returns the canonical role. Normalise anyway so a legacy
      // row cannot slip through, and never invent one.
      final rawRole = user['role'];
      final role = UserRoles.normalize(rawRole is String ? rawRole : null);
      final nameValue = user['name'];
      final name =
          nameValue is String && nameValue.isNotEmpty ? nameValue : 'User';
      if (role == null || role == UserRoles.pending) {
        throw StateError('Server returned no usable role. Access denied.');
      }
      ref.read(userRoleProvider.notifier).hydrateFromSession(role);
      // Identity, not just permission: the header greets this person.
      ref.read(signedInNameProvider.notifier).state = name;
      // The branch on the profile is the terminal this person works at. It used
      // to be ignored, so everybody started on the launch branch (Mbagala) no
      // matter where they were posted - and a manager could then "switch" to a
      // branch they do not run.
      final branchValue = user['branch'];
      final branch = branchValue is String ? branchValue.trim() : '';
      ref.read(signedInBranchProvider.notifier).state =
          branch.isEmpty ? null : branch;
      ref.read(activeBranchProvider.notifier).adoptAssignedBranch(branch);
      final avatarValue = user['avatar'];
      ref.read(signedInAvatarProvider.notifier).state =
          avatarValue is String && avatarValue.trim().isNotEmpty
              ? avatarValue
              : null;
      // Routing is on the canonical role, not on a substring of the label.
      final landsOnAdmin =
          role == UserRoles.superAdmin || role == UserRoles.branchManager;
      if (landsOnAdmin) {
        context.go('/admin');
      } else {
        context.go('/home');
      }
      LimsToast.show(
        context,
        landsOnAdmin
            ? 'Welcome to Admin Console, $name'
            : 'Welcome back, $name',
        isSuccess: true,
      );
    } catch (e) {
      if (!mounted) return;
      final msg = e is StateError
          ? e.message
          : 'Login failed. Check connection and try again.';
      LimsToast.show(context, msg, isError: true);
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  /// The demo identities are chosen, not typed.
  ///
  /// One tap fills both fields and marks the tile, so whoever is holding the
  /// phone at the counter can see which identity the till is about to use
  /// without reading an email off a screen in front of a customer.
  void _pickDemoAccount(String email) {
    HapticFeedback.selectionClick();
    setState(() {
      _selectedDemo = email;
      _phoneCtrl.text = email;
      _passCtrl.text = AppConstants.demoPassword;
    });
    FocusScope.of(context).unfocus();
  }

  OutlineInputBorder _border(Color color, {double width = 1}) =>
      OutlineInputBorder(
        borderRadius: BorderRadius.circular(15),
        borderSide: BorderSide(color: color, width: width),
      );

  Widget _field({
    required TextEditingController controller,
    required IconData icon,
    required String hint,
    bool obscure = false,
    bool revealable = false,
    TextInputType? keyboard,
    ValueChanged<String>? onChanged,
  }) {
    return TextField(
      controller: controller,
      obscureText: obscure && !_showPassword,
      keyboardType: keyboard,
      onChanged: onChanged,
      cursorColor: _accent,
      style: const TextStyle(
        fontSize: 14.5,
        fontWeight: FontWeight.w600,
        color: _ink,
      ),
      decoration: InputDecoration(
        filled: true,
        fillColor: _surface.withValues(alpha: 0.94),
        hintText: hint,
        hintStyle: const TextStyle(fontSize: 13.5, color: _faint),
        prefixIcon: Icon(icon, size: 19, color: _faint),
        prefixIconConstraints:
            const BoxConstraints(minWidth: 46, minHeight: 46),
        suffixIcon: revealable
            ? IconButton(
                onPressed: () => setState(() => _showPassword = !_showPassword),
                icon: Icon(
                  _showPassword
                      ? Icons.visibility_off_rounded
                      : Icons.visibility_rounded,
                  size: 18,
                  color: _faint,
                ),
                splashRadius: 20,
                tooltip: _showPassword ? 'Hide password' : 'Show password',
              )
            : null,
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 17),
        border: _border(_line),
        enabledBorder: _border(_line),
        focusedBorder: _border(_accent.withValues(alpha: 0.85), width: 1.4),
        errorBorder: _border(AppTheme.errorColor.withValues(alpha: 0.8)),
        focusedErrorBorder: _border(AppTheme.errorColor),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final locale = ref.watch(localeProvider);

    return Scaffold(
      backgroundColor: _page,
      body: Stack(
        children: [
          const Positioned.fill(child: _AsciiBackdrop()),
          SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(24, 10, 24, 30),
                child: ConstrainedBox(
                  // A form is read, not scanned. Even on a 27" monitor the eye
                  // stays on one short column here.
                  constraints: const BoxConstraints(maxWidth: 430),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const _TopBar(),
                      const SizedBox(height: 44),

                      // The reference puts the words where the light has already
                      // faded out: the field is the artwork, the sentence is the
                      // content, and they never fight for the same pixels.
                      Text(
                        tr(locale, 'login.welcome'),
                        style: const TextStyle(
                          fontSize: 34,
                          height: 1.06,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -1.2,
                          color: _ink,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        tr(locale, 'login.subtitle'),
                        style: const TextStyle(
                          fontSize: 14.5,
                          height: 1.55,
                          fontWeight: FontWeight.w500,
                          color: _muted,
                        ),
                      ),
                      const SizedBox(height: 30),

                      // Showcase only, compiled out with the flag. Six
                      // identities, each one a tap away, because a visitor must
                      // be able to become the manager or the auditor without
                      // being handed a password out of band.
                      if (AppConstants.prefillDemoCredentials) ...[
                        _DemoAccountsCard(
                          locale: locale,
                          selected: _selectedDemo,
                          onPick: _pickDemoAccount,
                        ),
                        const SizedBox(height: 14),
                      ],

                      _field(
                        controller: _phoneCtrl,
                        icon: Icons.alternate_email_rounded,
                        hint: tr(locale, 'login.email'),
                        keyboard: TextInputType.emailAddress,
                        onChanged: (value) {
                          final next =
                              AppConstants.demoAccounts.containsKey(value)
                                  ? value
                                  : null;
                          if (next != _selectedDemo) {
                            setState(() => _selectedDemo = next);
                          }
                        },
                      ),
                      const SizedBox(height: 10),
                      _field(
                        controller: _passCtrl,
                        icon: Icons.lock_outline_rounded,
                        hint: tr(locale, 'login.password'),
                        obscure: true,
                        revealable: true,
                      ),
                      const SizedBox(height: 6),

                      Row(
                        children: [
                          Checkbox(
                            value: _rememberMe,
                            onChanged: (v) =>
                                setState(() => _rememberMe = v ?? true),
                            activeColor: Colors.white,
                            checkColor: _page,
                            side: const BorderSide(color: _lineStrong, width: 1.4),
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(5)),
                            materialTapTargetSize:
                                MaterialTapTargetSize.shrinkWrap,
                            visualDensity: VisualDensity.compact,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            tr(locale, 'login.remember'),
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: _muted,
                            ),
                          ),
                          const Spacer(),
                          TextButton(
                            onPressed: () => LimsToast.show(
                              context,
                              'Contact your administrator to reset your password.',
                            ),
                            style: TextButton.styleFrom(
                              padding: const EdgeInsets.symmetric(horizontal: 6),
                              minimumSize: const Size(0, 36),
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            child: Text(
                              tr(locale, 'login.forgot'),
                              style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: _accent,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),

                      SizedBox(
                        height: 54,
                        child: FilledButton(
                          onPressed: _isLoading ? null : _doLogin,
                          style: FilledButton.styleFrom(
                            backgroundColor: Colors.white,
                            foregroundColor: _page,
                            disabledBackgroundColor: const Color(0x38FFFFFF),
                            disabledForegroundColor: _faint,
                            elevation: 0,
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(16)),
                            textStyle: const TextStyle(
                              fontSize: 15.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          child: _isLoading
                              ? const SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(
                                      strokeWidth: 2.2, color: _page),
                                )
                              : Text(tr(locale, 'login.signIn')),
                        ),
                      ),
                      const SizedBox(height: 22),
                      Text(
                        AppConstants.companyName,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 10.5,
                          letterSpacing: 1.1,
                          fontWeight: FontWeight.w700,
                          color: Color(0x4DFFFFFF),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The light behind the page: GradientASCII in its veil shape, dissolving into
/// the near-black below it.
class _AsciiBackdrop extends StatelessWidget {
  const _AsciiBackdrop();

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Stack(
        fit: StackFit.expand,
        children: [
          const ColoredBox(color: _page),
          // The field already dies out on its own; the wash under it gives the
          // top of the page its colour so the characters are not floating on
          // pure black.
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: Alignment(0, -1.05),
                radius: 1.25,
                colors: <Color>[Color(0x331E3FD8), Color(0x0007070A)],
              ),
            ),
          ),
          const GradientAscii(
            shape: AsciiShape.veil,
            cellSize: 17,
            density: 0.55,
            glyphOpacity: 0.9,
            softness: 0.10,
            drift: Duration(seconds: 16),
            tapBurst: false,
          ),
          // A gradient, not a sheet: the form has to land on calm ground, and
          // the change from light to page should have no edge anybody can see.
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: <Color>[Color(0x0007070A), Color(0xE607070A), _page],
                stops: <double>[0.26, 0.58, 1.0],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Brand on the left, language on the right. The switch has to be reachable
/// *before* signing in: the whole form is translated, and a cashier who reads
/// Swahili should not have to log in to English to change it.
class _TopBar extends StatelessWidget {
  const _TopBar();

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            gradient: AppTheme.brandGradient,
            borderRadius: BorderRadius.circular(11),
            boxShadow: const [
              BoxShadow(
                color: Color(0x4D1B6EF3),
                blurRadius: 18,
                offset: Offset(0, 6),
              ),
            ],
          ),
          child:
              const Icon(Icons.smartphone_rounded, color: Colors.white, size: 18),
        ),
        const SizedBox(width: 9),
        const Text(
          'LIMS',
          style: TextStyle(
            fontSize: 16.5,
            fontWeight: FontWeight.w800,
            letterSpacing: 0.6,
            color: _ink,
          ),
        ),
        const Spacer(),
        const _LanguagePill(),
      ],
    );
  }
}

class _LanguagePill extends ConsumerWidget {
  const _LanguagePill();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final locale = ref.watch(localeProvider);
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: _surface.withValues(alpha: 0.9),
        borderRadius: BorderRadius.circular(99),
        border: Border.all(color: _line),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final code in const <String>['en', 'sw'])
            GestureDetector(
              onTap: () {
                if (locale.languageCode == code) return;
                HapticFeedback.selectionClick();
                final next = Locale(code);
                ref.read(localeProvider.notifier).state = next;
                LocaleStore.save(next);
              },
              child: AnimatedContainer(
                duration: Motion.tap,
                curve: Motion.standard,
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: locale.languageCode == code
                      ? Colors.white
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(
                  code.toUpperCase(),
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.7,
                    color: locale.languageCode == code ? _page : _faint,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// The demo identities, as tiles you can see yourself in.
class _DemoAccountsCard extends StatelessWidget {
  const _DemoAccountsCard({
    required this.locale,
    required this.selected,
    required this.onPick,
  });

  final Locale locale;
  final String? selected;
  final ValueChanged<String> onPick;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
      decoration: BoxDecoration(
        color: _surface.withValues(alpha: 0.96),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: _line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.bolt_rounded, size: 15, color: _accent),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  tr(locale, 'login.demoTitle'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: _ink,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              _PasswordPill(locale: locale),
            ],
          ),
          const SizedBox(height: 3),
          Text(
            tr(locale, 'login.demoHint'),
            style: const TextStyle(
              fontSize: 11,
              height: 1.35,
              fontWeight: FontWeight.w500,
              color: _faint,
            ),
          ),
          const SizedBox(height: 10),
          LayoutBuilder(
            builder: (context, constraints) {
              // Two columns as soon as there is room: six full-width rows would
              // push the password field off a phone screen entirely.
              final twoUp = constraints.maxWidth >= 300;
              final width = twoUp
                  ? (constraints.maxWidth - 8) / 2
                  : constraints.maxWidth;
              return Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final entry in AppConstants.demoAccounts.entries)
                    SizedBox(
                      width: width,
                      child: _DemoTile(
                        email: entry.key,
                        role: entry.value['role'] ?? '',
                        selected: entry.key == selected,
                        onTap: () => onPick(entry.key),
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _DemoTile extends StatelessWidget {
  const _DemoTile({
    required this.email,
    required this.role,
    required this.selected,
    required this.onTap,
  });

  final String email;
  final String role;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ink = _roleInk(role);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: AnimatedContainer(
          duration: Motion.tap,
          curve: Motion.standard,
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 8),
          decoration: BoxDecoration(
            color: selected ? const Color(0x1F1B6EF3) : _surfaceHi,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: selected ? _accent : _line,
              width: selected ? 1.4 : 1,
            ),
          ),
          child: Row(
            children: [
              // The check rides on the badge instead of sitting at the end of
              // the row: a trailing icon cost ~24px of the 88px a role like
              // "Branch Manager" needs.
              Stack(
                clipBehavior: Clip.none,
                children: [
                  Container(
                    width: 24,
                    height: 24,
                    decoration: BoxDecoration(
                      color: ink.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(7),
                    ),
                    child: Icon(_roleIcon(role), size: 14, color: ink),
                  ),
                  if (selected)
                    Positioned(
                      right: -3,
                      bottom: -3,
                      child: Container(
                        width: 13,
                        height: 13,
                        decoration: BoxDecoration(
                          color: Colors.white,
                          shape: BoxShape.circle,
                          border: Border.all(color: _page, width: 1.5),
                        ),
                        child: const Icon(Icons.check_rounded,
                            size: 9, color: _page),
                      ),
                    ),
                ],
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      role,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 11.5,
                        height: 1.2,
                        fontWeight: FontWeight.w800,
                        color: _ink,
                      ),
                    ),
                    const SizedBox(height: 1),
                    // The mailbox half of the address: on a phone the domain is
                    // the part that never differs.
                    Text(
                      email.split('@').first,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 9.5,
                        height: 1.2,
                        fontWeight: FontWeight.w600,
                        color: _faint,
                        fontFamily: 'monospace',
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The shared demo password, tappable so nobody has to spell it to the counter.
class _PasswordPill extends StatelessWidget {
  const _PasswordPill({required this.locale});

  final Locale locale;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: () {
        Clipboard.setData(const ClipboardData(text: AppConstants.demoPassword));
        LimsToast.show(context, tr(locale, 'login.demoCopied'), isSuccess: true);
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: const Color(0x1A1B6EF3),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: const Color(0x4D8FBBFF)),
        ),
        child: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              AppConstants.demoPassword,
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.2,
                color: _accent,
                fontFamily: 'monospace',
              ),
            ),
            SizedBox(width: 5),
            Icon(Icons.copy_rounded, size: 12, color: _accent),
          ],
        ),
      ),
    );
  }
}

IconData _roleIcon(String role) {
  switch (role) {
    case UserRoles.superAdmin:
      return Icons.shield_rounded;
    case UserRoles.branchManager:
      return Icons.badge_rounded;
    case UserRoles.loanOfficer:
      return Icons.handshake_rounded;
    case UserRoles.storekeeper:
      return Icons.inventory_2_rounded;
    case UserRoles.counterCashier:
      return Icons.point_of_sale_rounded;
    case UserRoles.auditor:
      return Icons.fact_check_rounded;
    default:
      return Icons.person_rounded;
  }
}

/// The role inks are lifted for a dark page: the light-mode ones (#0B4FCE and
/// friends) disappear on #07070A, which would leave six identical grey dots.
Color _roleInk(String role) {
  switch (role) {
    case UserRoles.superAdmin:
      return const Color(0xFF8FBBFF);
    case UserRoles.branchManager:
      return const Color(0xFFB9A4FF);
    case UserRoles.loanOfficer:
      return const Color(0xFF7BE3F0);
    case UserRoles.storekeeper:
      return const Color(0xFFF7C46C);
    case UserRoles.counterCashier:
      return const Color(0xFF6EE7B7);
    case UserRoles.auditor:
      return const Color(0xFFB6C2D2);
    default:
      return _accent;
  }
}
