import 'package:material_ui/material_ui.dart';

import '../services/hatchery_controller.dart';
import 'register_screen.dart';

class LoginScreen extends StatefulWidget {
  final HatcheryController controller;
  const LoginScreen({super.key, required this.controller});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _emailCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  final _inviteCodeCtrl = TextEditingController();
  bool _loading = false;
  String? _error;

  @override
  void dispose() {
    _emailCtrl.dispose();
    _passCtrl.dispose();
    _inviteCodeCtrl.dispose();
    super.dispose();
  }

  Future<void> _forgotPassword() async {
    final resetEmailCtrl = TextEditingController(text: _emailCtrl.text.trim());
    final email = await showDialog<String>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Mot de passe oublié'),
          content: TextField(
            controller: resetEmailCtrl,
            keyboardType: TextInputType.emailAddress,
            decoration: const InputDecoration(
              labelText: 'Email',
              prefixIcon: Icon(Icons.email_outlined),
              border: OutlineInputBorder(),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Annuler'),
            ),
            FilledButton(
              onPressed: () =>
                  Navigator.pop(dialogContext, resetEmailCtrl.text.trim()),
              child: const Text('Envoyer'),
            ),
          ],
        );
      },
    );
    resetEmailCtrl.dispose();

    if (email == null || email.isEmpty) return;
    if (!email.contains('@')) {
      setState(() {
        _error = 'Veuillez saisir une adresse email valide.';
      });
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
    });
    final sent = await widget.controller.sendPasswordResetEmail(email);
    if (!mounted) return;
    setState(() {
      _loading = false;
      _error = sent
          ? null
          : 'Impossible d’envoyer l’email de réinitialisation.';
    });
    if (sent) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Un email de réinitialisation a été envoyé.'),
        ),
      );
    }
  }

  Future<void> _googleSignIn() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final ok = await widget.controller.signInWithGoogle();
    if (!ok && mounted) {
      setState(() {
        _loading = false;
        _error =
            widget.controller.authenticationError ??
            'Connexion Google impossible. Vérifiez la configuration Firebase.';
      });
    }
  }

  Future<void> _submit() async {
    final email = _emailCtrl.text.trim();
    final password = _passCtrl.text;
    if (email.isEmpty || password.isEmpty) {
      setState(() {
        _loading = false;
        _error = 'Veuillez saisir votre email et votre mot de passe.';
      });
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    final ok = await widget.controller.login(email, password);
    if (!ok && mounted) {
      setState(() {
        _loading = false;
        _error =
            widget.controller.authenticationError ??
            'Échec de connexion. Vérifiez vos identifiants Firebase.';
      });
    }
  }

  Future<void> _sendVerificationEmail() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final sent = await widget.controller.sendVerificationEmailForPendingUser();
    if (!mounted) return;
    setState(() {
      _loading = false;
      _error =
          widget.controller.authenticationError ??
          (sent ? 'E-mail de vérification envoyé.' : null);
    });
  }

  Future<void> _checkEmailVerification() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final verified = await widget.controller.refreshPendingEmailVerification();
    if (!mounted) return;
    setState(() {
      _loading = false;
      _error = verified ? null : widget.controller.authenticationError;
    });
  }

  Future<void> _activateInvite() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final verified = await widget.controller.refreshPendingEmailVerification();
    if (!verified) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = widget.controller.authenticationError;
      });
      return;
    }

    final activated = await widget.controller.redeemInvite(
      _inviteCodeCtrl.text,
    );
    if (!mounted) return;
    setState(() {
      _loading = false;
      _error = activated ? null : widget.controller.authenticationError;
    });
  }

  Future<void> _signOutPendingUser() async {
    await widget.controller.logout();
    if (mounted) setState(() => _error = null);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF0F9FF),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Card(
              elevation: 3,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.water_drop,
                      size: 56,
                      color: Color(0xFF0369A1),
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'Smart Hatchery Pro',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Connexion sécurisée Firebase Auth',
                      style: TextStyle(color: Colors.grey[600], fontSize: 13),
                    ),
                    const SizedBox(height: 24),
                    TextField(
                      controller: _emailCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Email',
                        prefixIcon: Icon(Icons.email_outlined),
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      controller: _passCtrl,
                      obscureText: true,
                      decoration: const InputDecoration(
                        labelText: 'Mot de passe',
                        prefixIcon: Icon(Icons.lock_outline),
                        border: OutlineInputBorder(),
                      ),
                    ),
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton(
                        onPressed: _loading ? null : _forgotPassword,
                        child: const Text('Mot de passe oublié ?'),
                      ),
                    ),
                    if (_error != null) ...[
                      const SizedBox(height: 12),
                      Text(
                        _error!,
                        style: const TextStyle(color: Colors.red),
                        textAlign: TextAlign.center,
                      ),
                    ],
                    if (widget.controller.hasPendingActivation) ...[
                      const SizedBox(height: 20),
                      const Divider(),
                      const SizedBox(height: 12),
                      const Text(
                        'Activer un compte invité',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        widget.controller.pendingUserEmail ?? '',
                        style: TextStyle(color: Colors.grey[700], fontSize: 13),
                      ),
                      if (!widget.controller.pendingUserEmailVerified) ...[
                        const SizedBox(height: 8),
                        const Text(
                          'Vérifiez votre adresse e-mail avant d’utiliser le code.',
                          textAlign: TextAlign.center,
                        ),
                        TextButton(
                          onPressed: _loading ? null : _sendVerificationEmail,
                          child: const Text(
                            'Renvoyer l’e-mail de vérification',
                          ),
                        ),
                        OutlinedButton(
                          onPressed: _loading ? null : _checkEmailVerification,
                          child: const Text('J’ai vérifié mon e-mail'),
                        ),
                      ] else ...[
                        const SizedBox(height: 12),
                        TextField(
                          controller: _inviteCodeCtrl,
                          textCapitalization: TextCapitalization.characters,
                          decoration: const InputDecoration(
                            labelText: 'Code d’invitation',
                            prefixIcon: Icon(Icons.key_outlined),
                            border: OutlineInputBorder(),
                          ),
                        ),
                        const SizedBox(height: 10),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton(
                            onPressed: _loading ? null : _activateInvite,
                            child: const Text('Activer le compte'),
                          ),
                        ),
                      ],
                      TextButton(
                        onPressed: _loading ? null : _signOutPendingUser,
                        child: const Text('Utiliser un autre compte'),
                      ),
                    ],
                    const SizedBox(height: 20),
                    SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: FilledButton(
                        onPressed: _loading ? null : _submit,
                        child: _loading
                            ? const SizedBox(
                                width: 22,
                                height: 22,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Text('Se connecter'),
                      ),
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: OutlinedButton.icon(
                        onPressed: _loading ? null : _googleSignIn,
                        icon: const Icon(Icons.g_mobiledata),
                        label: const Text('Continuer avec Google'),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextButton(
                      onPressed: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (context) =>
                                RegisterScreen(controller: widget.controller),
                          ),
                        );
                      },
                      child: const Text('Créer un compte (Inscription)'),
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
