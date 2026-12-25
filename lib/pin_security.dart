import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

class PinGate extends StatefulWidget {
  final Widget child;
  static final GlobalKey globalKey = GlobalKey();
  static void lockWorkspace() =>
      (globalKey.currentState as _PinGateState?)?._lockWorkspace();

  const PinGate({required this.child, super.key});

  @override
  State<PinGate> createState() => _PinGateState();
}

class _PinGateState extends State<PinGate> with WidgetsBindingObserver {
  static const _saltKey = 'security.pin.salt';
  static const _hashKey = 'security.pin.hash';
  static const _ownerKey = 'profile.owner';
  static const _businessKey = 'profile.business';
  static const _iterations = 120000;

  final _pin = TextEditingController();
  final _repeat = TextEditingController();
  final _owner = TextEditingController();
  final _business = TextEditingController();
  final _pbkdf2 = Pbkdf2(
    macAlgorithm: Hmac.sha256(),
    iterations: _iterations,
    bits: 256,
  );

  SharedPreferences? _prefs;
  Timer? _idleTimer;
  DateTime _lastActivity = DateTime.now();
  bool _loading = true;
  bool _configured = false;
  bool _unlocked = false;
  bool _busy = false;
  bool _obscure = true;
  int _failedAttempts = 0;
  DateTime? _lockedUntil;
  String _message = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _initialize();
    _idleTimer = Timer.periodic(const Duration(seconds: 15), (_) {
      if (_unlocked &&
          DateTime.now().difference(_lastActivity) >= const Duration(minutes: 5)) {
        _lockWorkspace();
      }
    });
  }

  Future<void> _initialize() async {
    _prefs = await SharedPreferences.getInstance();
    _configured = _prefs!.getString(_hashKey) != null &&
        _prefs!.getString(_saltKey) != null;
    if (mounted) setState(() => _loading = false);
  }

  Future<List<int>> _derive(String pin, List<int> salt) async {
    final key = await _pbkdf2.deriveKey(
      secretKey: SecretKey(utf8.encode(pin)),
      nonce: salt,
    );
    return key.extractBytes();
  }

  Future<void> _createAccount() async {
    final owner = _owner.text.trim();
    final business = _business.text.trim();
    final pin = _pin.text;
    if (owner.isEmpty || business.isEmpty) {
      setState(() => _message = 'Enter owner name and business name.');
      return;
    }
    if (!RegExp(r'^\d{6,8}$').hasMatch(pin)) {
      setState(() => _message = 'PIN must contain 6 to 8 digits.');
      return;
    }
    if (pin != _repeat.text) {
      setState(() => _message = 'PINs do not match.');
      return;
    }
    setState(() { _busy = true; _message = ''; });
    try {
      final random = Random.secure();
      final salt = List<int>.generate(16, (_) => random.nextInt(256));
      final hash = await _derive(pin, salt);
      await _prefs!.setString(_saltKey, base64Encode(salt));
      await _prefs!.setString(_hashKey, base64Encode(hash));
      await _prefs!.setString(_ownerKey, owner);
      await _prefs!.setString(_businessKey, business);
      if (mounted) setState(() {
        _configured = true;
        _unlocked = true;
        _busy = false;
        _lastActivity = DateTime.now();
      });
    } catch (e) {
      if (mounted) setState(() { _busy = false; _message = 'Account setup failed: $e'; });
    }
  }

  Future<void> _unlock() async {
    final until = _lockedUntil;
    if (until != null && DateTime.now().isBefore(until)) {
      setState(() => _message =
          'Too many attempts. Try again in ${until.difference(DateTime.now()).inSeconds + 1} seconds.');
      return;
    }
    if (!RegExp(r'^\d{6,8}$').hasMatch(_pin.text)) {
      setState(() => _message = 'Enter your 6 to 8 digit PIN.');
      return;
    }
    setState(() { _busy = true; _message = ''; });
    try {
      final salt = base64Decode(_prefs!.getString(_saltKey)!);
      final expected = base64Decode(_prefs!.getString(_hashKey)!);
      final actual = await _derive(_pin.text, salt);
      var difference = actual.length ^ expected.length;
      for (var i = 0; i < min(actual.length, expected.length); i++) {
        difference |= actual[i] ^ expected[i];
      }
      if (difference == 0) {
        _pin.clear();
        if (mounted) setState(() {
          _busy = false;
          _unlocked = true;
          _failedAttempts = 0;
          _lockedUntil = null;
          _lastActivity = DateTime.now();
          _message = '';
        });
      } else {
        _failedAttempts++;
        if (_failedAttempts >= 5) {
          _lockedUntil = DateTime.now().add(const Duration(minutes: 1));
          _failedAttempts = 0;
        }
        if (mounted) setState(() {
          _busy = false;
          _pin.clear();
          _message = _lockedUntil == null
              ? 'Incorrect PIN. Please try again.'
              : 'Too many attempts. Wait one minute.';
        });
      }
    } catch (_) {
      if (mounted) setState(() { _busy = false; _message = 'Could not verify PIN.'; });
    }
  }

  void _recordActivity() {
    _lastActivity = DateTime.now();
  }

  void _lockWorkspace() {
    if (!mounted || !_unlocked) return;
    setState(() {
      _unlocked = false;
      _pin.clear();
      _message = 'Workspace locked after inactivity.';
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.detached) {
      _lockWorkspace();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _idleTimer?.cancel();
    _pin.dispose();
    _repeat.dispose();
    _owner.dispose();
    _business.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (_unlocked) {
      return Listener(
        onPointerDown: (_) => _recordActivity(),
        onPointerMove: (_) => _recordActivity(),
        child: widget.child,
      );
    }
    final setup = !_configured;
    return Scaffold(
      backgroundColor: const Color(0xff102b67),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(22),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Card(
              elevation: 8,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 58, height: 58,
                      decoration: BoxDecoration(
                        color: const Color(0xffffc857),
                        borderRadius: BorderRadius.circular(17),
                      ),
                      child: const Icon(Icons.storefront_rounded,
                          color: Color(0xff102b67), size: 32),
                    ),
                    const SizedBox(height: 14),
                    Text(setup ? 'Create your My Store account' : 'My Store',
                      style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
                    const SizedBox(height: 6),
                    Text(setup
                        ? 'Set up your business and owner PIN to protect this workspace.'
                        : 'Enter your owner PIN to unlock the workspace.',
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Colors.black54)),
                    const SizedBox(height: 18),
                    if (setup) ...[
                      TextField(controller: _owner,
                        decoration: const InputDecoration(labelText: 'Owner name')),
                      const SizedBox(height: 10),
                      TextField(controller: _business,
                        decoration: const InputDecoration(labelText: 'Business name')),
                      const SizedBox(height: 10),
                    ],
                    TextField(
                      controller: _pin,
                      obscureText: _obscure,
                      keyboardType: TextInputType.number,
                      maxLength: 8,
                      onSubmitted: (_) => setup ? _createAccount() : _unlock(),
                      decoration: InputDecoration(
                        labelText: setup ? 'Create 6 to 8 digit PIN' : 'Owner PIN',
                        counterText: '',
                        suffixIcon: IconButton(
                          onPressed: () => setState(() => _obscure = !_obscure),
                          icon: Icon(_obscure ? Icons.visibility : Icons.visibility_off),
                        ),
                      ),
                    ),
                    if (setup) ...[
                      const SizedBox(height: 10),
                      TextField(
                        controller: _repeat,
                        obscureText: true,
                        keyboardType: TextInputType.number,
                        maxLength: 8,
                        decoration: const InputDecoration(
                          labelText: 'Confirm PIN', counterText: ''),
                      ),
                    ],
                    if (_message.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Text(_message, textAlign: TextAlign.center,
                        style: const TextStyle(color: Colors.red)),
                    ],
                    const SizedBox(height: 16),
                    SizedBox(width: double.infinity, child: FilledButton(
                      onPressed: _busy ? null : (setup ? _createAccount : _unlock),
                      child: _busy
                          ? const SizedBox(width: 20, height: 20,
                              child: CircularProgressIndicator(strokeWidth: 2))
                          : Text(setup ? 'Create account' : 'Unlock workspace'),
                    )),
                    if (!setup) ...[
                      const SizedBox(height: 10),
                      Text('For PIN recovery, use the shop administrator recovery process.',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodySmall),
                    ],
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
