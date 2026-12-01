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
import '../../../core/widgets/brand_mark.dart';
import '../../../core/widgets/responsive.dart';
import '../../../core/widgets/ui_kit.dart';

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  bool _rememberMe = true;
  bool _isLoading = false;
  /// Which demo identity the form currently holds, so its tile can show it is
  /// the one that will be used. Null when the email is not one of ours.
  String? _selectedDemo;
  // P0: no prefilled demo credentials.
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
      // The old `role.toLowerCase().contains('admin')` test sent a Branch
      // Manager to /home and would have sent an 'Auditor' anywhere it liked.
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

  @override
  Widget build(BuildContext context) {
    final locale = ref.watch(localeProvider);
    // Wide windows get the art in the panel beside the form; a phone gets it as
    // the first thing on the page, because there is no second column to hold it.
    final wide = MediaQuery.sizeOf(context).width >= LimsBreakpoints.rail;

    final Widget form = Scaffold(
      backgroundColor: AppTheme.canvas,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (wide) ...[
                  const _BrandRow(),
                  const SizedBox(height: 24),
                  Text(
                    tr(locale, 'login.welcome'),
                    style: const TextStyle(
                      fontSize: 26,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.5,
                      color: AppTheme.ink900,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    tr(locale, 'login.subtitle'),
                    style: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w500,
                      color: AppTheme.ink500,
                    ),
                  ),
                  const SizedBox(height: 22),
                ] else ...[
                  _AsciiHero(locale: locale),
                  const SizedBox(height: 18),
                ],

                // Showcase only. Six identities, each one a tap away, because
                // the demo is the product to anyone who has not used it yet:
                // a visitor must be able to become the manager or the auditor
                // without being handed a password out of band. Compiled out
                // with the flag, so a production build never shows this card.
                if (AppConstants.prefillDemoCredentials) ...[
                  _DemoAccountsCard(
                    locale: locale,
                    selected: _selectedDemo,
                    onPick: _pickDemoAccount,
                  ),
                  const SizedBox(height: 16),
                ],

                // Email Field.
                //
                // Was labelled "Phone number". Staff are provisioned with a
                // work email that doubles as the username (a driver without a
                // personal address still gets e.g. driver01@mbagala.lims.co.tz),
                // and Supabase Auth signs in by email.
                _buildInputField(
                  controller: _phoneCtrl,
                  icon: Icons.alternate_email_rounded,
                  hint: tr(locale, 'login.email'),
                  onChanged: (value) {
                    final next = AppConstants.demoAccounts.containsKey(value)
                        ? value
                        : null;
                    if (next != _selectedDemo) {
                      setState(() => _selectedDemo = next);
                    }
                  },
                ),
                const SizedBox(height: 12),

                // Password Field
                _buildInputField(
                  controller: _passCtrl,
                  icon: Icons.lock_outline_rounded,
                  hint: tr(locale, 'login.password'),
                  obscure: true,
                ),
                const SizedBox(height: 14),

                // Remember Me & Forgot Password Row
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        Checkbox(
                          value: _rememberMe,
                          onChanged: (v) =>
                              setState(() => _rememberMe = v ?? true),
                          activeColor: AppTheme.brand600,
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(4)),
                        ),
                        Text(
                          tr(locale, 'login.remember'),
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: AppTheme.ink500,
                          ),
                        ),
                      ],
                    ),
                    TextButton(
                      onPressed: () => LimsToast.show(
                        context,
                        'Contact your administrator to reset your password.',
                      ),
                      child: Text(
                        tr(locale, 'login.forgot'),
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: AppTheme.brand600,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),

                // Primary Submit Button
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: _isLoading ? null : _doLogin,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.brand600,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16)),
                      elevation: 0,
                    ),
                    child: _isLoading
                        ? const SizedBox(
                            width: 22,
                            height: 22,
                            child: CircularProgressIndicator(
                                strokeWidth: 2.2, color: Colors.white),
                          )
                        : const Text(
                            'Log in',
                            style: TextStyle(
                                fontSize: 14.5, fontWeight: FontWeight.w700),
                          ),
                  ),
                ),
                const SizedBox(height: 14),
              ],
            ),
          ),
        ),
      ),
    );

    // On a wide window the form sits beside a brand panel instead of floating
    // alone in the middle of an empty page. The split is a layout decision only:
    // the same form widget, the same controllers, the same submit path.
    if (!wide) return form;
    return _LoginSplit(form: form, locale: locale);
  }

  Widget _buildInputField({
    required TextEditingController controller,
    required IconData icon,
    required String hint,
    bool obscure = false,
    ValueChanged<String>? onChanged,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 3),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE2E8F0)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0A0F3478),
            blurRadius: 16,
            offset: Offset(0, 3),
          ),
        ],
      ),
      child: Row(
        children: [
          Icon(icon, size: 19, color: AppTheme.ink500),
          const SizedBox(width: 10),
          Expanded(
            child: TextField(
              controller: controller,
              obscureText: obscure,
              onChanged: onChanged,
              style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: AppTheme.ink900),
              decoration: InputDecoration(
                border: InputBorder.none,
                hintText: hint,
                hintStyle:
                    const TextStyle(fontSize: 13, color: Color(0xFF9AA8BF)),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The small brand row the wide form keeps above the headline.
class _BrandRow extends StatelessWidget {
  const _BrandRow();

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            gradient: AppTheme.brandGradient,
            borderRadius: BorderRadius.circular(13),
            boxShadow: const [
              BoxShadow(
                color: Color(0x331B6EF3),
                blurRadius: 16,
                offset: Offset(0, 6),
              ),
            ],
          ),
          child: const Icon(Icons.smartphone_rounded,
              color: Colors.white, size: 22),
        ),
        const SizedBox(width: 10),
        const Text(
          'LIMS',
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w800,
            letterSpacing: 0.8,
            color: AppTheme.ink900,
          ),
        ),
      ],
    );
  }
}

/// The light on a phone: React Bits' GradientASCII over the brand blue.
///
/// The words sit on a scrim rather than directly on the characters. ASCII behind
/// a sentence is beautiful in a poster and unreadable on a 360px phone: the
/// scrim keeps the two lines at full contrast and lets the art live at the top.
class _AsciiHero extends StatelessWidget {
  const _AsciiHero({required this.locale});

  final Locale locale;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(26),
      child: SizedBox(
        height: 212,
        child: Stack(
          fit: StackFit.expand,
          children: [
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: <Color>[Color(0xFF04102E), Color(0xFF07205C)],
                ),
              ),
            ),
            const GradientAscii(
              cellSize: 15,
              density: 0.82,
              glyphOpacity: 0.95,
              intro: true,
              drift: Duration(seconds: 9),
            ),
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: <Color>[Color(0x0004102E), Color(0xE604102E)],
                  stops: <double>[0.52, 1.0],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  const BrandLockup(
                      size: 30, showTagline: true, onDark: true),
                  const SizedBox(height: 12),
                  Text(
                    tr(locale, 'login.welcome'),
                    style: const TextStyle(
                      fontSize: 24,
                      height: 1.15,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.5,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    tr(locale, 'login.subtitle'),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      height: 1.45,
                      fontWeight: FontWeight.w500,
                      color: Colors.white.withValues(alpha: 0.82),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The demo identities, as tiles you can see yourself in.
///
/// Before this, six accounts were printed as two columns of 10.5px text with a
/// tiny USE label, which read as a footnote rather than as a choice — and the
/// choice is the whole point of a demo build.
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
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppTheme.border),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0A0F3478),
            blurRadius: 18,
            offset: Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.bolt_rounded, size: 15, color: AppTheme.brand600),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  tr(locale, 'login.demoTitle'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: AppTheme.ink900,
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
              color: AppTheme.ink500,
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
            color: selected ? AppTheme.brand50 : AppTheme.surfaceMuted,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: selected ? AppTheme.brand600 : AppTheme.border,
              width: selected ? 1.4 : 1,
            ),
          ),
          child: Row(
            children: [
              // The check rides on the badge instead of sitting at the end of
              // the row: a trailing icon cost ~24px of the 88px a role like
              // "Branch Manager" needs, and an ellipsised role name in a list of
              // roles is the one thing this card cannot afford.
              Stack(
                clipBehavior: Clip.none,
                children: [
                  Container(
                    width: 24,
                    height: 24,
                    decoration: BoxDecoration(
                      color: ink.withValues(alpha: 0.12),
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
                          color: AppTheme.brand600,
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white, width: 1.5),
                        ),
                        child: const Icon(Icons.check_rounded,
                            size: 9, color: Colors.white),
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
                        color: AppTheme.ink900,
                      ),
                    ),
                    const SizedBox(height: 1),
                    // The mailbox half of the address, not the whole thing: on a
                    // phone the domain is the part that never differs.
                    Text(
                      email.split('@').first,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 9.5,
                        height: 1.2,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.ink500,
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
          color: AppTheme.brand50,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: AppTheme.brand200),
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
                color: AppTheme.brand700,
                fontFamily: 'monospace',
              ),
            ),
            SizedBox(width: 5),
            Icon(Icons.copy_rounded, size: 12, color: AppTheme.brand600),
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

Color _roleInk(String role) {
  switch (role) {
    case UserRoles.superAdmin:
      return AppTheme.brand700;
    case UserRoles.branchManager:
      return AppTheme.accent700;
    case UserRoles.loanOfficer:
      return AppTheme.iconCyan;
    case UserRoles.storekeeper:
      return AppTheme.warningColor;
    case UserRoles.counterCashier:
      return AppTheme.successColor;
    case UserRoles.auditor:
      return AppTheme.ink600;
    default:
      return AppTheme.brand600;
  }
}

/// The wide-screen login: brand panel on the left, form on the right.
class _LoginSplit extends StatelessWidget {
  const _LoginSplit({required this.form, required this.locale});

  final Widget form;
  final Locale locale;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: AppTheme.canvas,
      child: Row(
        children: [
          Expanded(flex: 11, child: _BrandPanel(locale: locale)),
          Expanded(
            flex: 9,
            child: Center(
              child: ConstrainedBox(
                // A form is read, not scanned: 460 keeps the eye on one short line
                // even on a 2560px monitor.
                constraints: const BoxConstraints(maxWidth: 460),
                child: form,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _BrandPanel extends StatelessWidget {
  const _BrandPanel({required this.locale});

  final Locale locale;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[Color(0xFF03091F), Color(0xFF061A47), Color(0xFF0A3EA3)],
          stops: <double>[0.0, 0.72, 1.0],
        ),
      ),
      child: Stack(
        children: [
          // The disc placeholders that used to sit here were a flat gradient's
          // way of pretending to have depth. This is real depth: a field of
          // light drawn as characters, and it costs one atlas draw a frame.
          const Positioned.fill(
            child: GradientAscii(
              cellSize: 17,
              density: 0.78,
              glyphOpacity: 0.8,
              intro: true,
              drift: Duration(seconds: 12),
            ),
          ),
          // White text over characters needs a floor: strongest behind the
          // words, thinning out towards the right where the art is.
          const Positioned.fill(
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.centerLeft,
                    end: Alignment.centerRight,
                    colors: <Color>[Color(0xC703091F), Color(0x1A03091F)],
                    stops: <double>[0.0, 0.9],
                  ),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(48),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const BrandLockup(
                    size: 54, vertical: true, showTagline: true, onDark: true),
                const SizedBox(height: 34),
                Text(
                  tr(locale, 'login.welcome'),
                  style: const TextStyle(
                    fontSize: 30,
                    height: 1.18,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.6,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(height: 12),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: Text(
                    tr(locale, 'login.subtitle'),
                    style: TextStyle(
                      fontSize: 14.5,
                      height: 1.5,
                      fontWeight: FontWeight.w500,
                      color: Colors.white.withValues(alpha: 0.84),
                    ),
                  ),
                ),
                const SizedBox(height: 40),
                Text(
                  AppConstants.companyName,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.1,
                    color: Colors.white.withValues(alpha: 0.66),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
