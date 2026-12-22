import 'package:flutter/material.dart';
import '../services/app_lock.dart';

/// Tapa toda la app mientras está bloqueada.
class LockGate extends StatefulWidget {
  final Widget child;
  final Future<void> Function() onUsePin;
  const LockGate({super.key, required this.child, required this.onUsePin});

  @override
  State<LockGate> createState() => _LockGateState();
}

class _LockGateState extends State<LockGate> with WidgetsBindingObserver {
  final _lock = AppLock.instance;
  bool _wasLocked = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _lock.addListener(_changed);
    _lock.load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _lock.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    setState(() {});
    if (_lock.locked && !_wasLocked) _lock.unlock();
    _wasLocked = _lock.locked;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) _lock.onPaused();
    if (state == AppLifecycleState.resumed) _lock.onResumed();
  }

  Future<void> _usePin() async {
    await widget.onUsePin();
    _lock.release();
  }

  @override
  Widget build(BuildContext context) {
    final covered = !_lock.loaded || _lock.locked;
    return Stack(
      children: [
        // Sin foco ni toques, y fuera del lector de pantalla, mientras se tapa.
        ExcludeSemantics(
          excluding: covered,
          child: ExcludeFocus(excluding: covered, child: widget.child),
        ),
        if (covered)
          Positioned.fill(
            child: Scaffold(
              body: !_lock.loaded
                  ? null
                  : Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.fingerprint, size: 56),
                          const SizedBox(height: 20),
                          OutlinedButton(
                              onPressed: _lock.unlock,
                              child: const Text('unlock()')),
                          const SizedBox(height: 8),
                          TextButton(
                              onPressed: _usePin,
                              child: const Text('entrar con el PIN del servidor',
                                  style: TextStyle(fontSize: 11))),
                        ],
                      ),
                    ),
            ),
          ),
      ],
    );
  }
}
