import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../services/api_client.dart';
import '../services/lan_discovery.dart';
import '../state/session_controller.dart';
import '../theme/app_theme.dart';
import '../widgets/brand_logo.dart';

enum _ToastKind { info, success, warning, error }

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key, required this.session});

  final SessionController session;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _serverController;
  final TextEditingController _usernameController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();

  bool _checkingServer = false;
  bool _discoveringLan = false;
  bool _submitting = false;
  bool _obscurePassword = true;
  bool? _needsSetup;
  String? _toastMessage;
  _ToastKind _toastKind = _ToastKind.info;
  Timer? _toastTimer;
  List<DiscoveredServer> _discoveredServers = const [];

  @override
  void initState() {
    super.initState();
    _serverController = TextEditingController(text: widget.session.serverUrl);
    _restoreLastUsername();
    final expiredMsg = widget.session.sessionExpiredMessage;
    if (expiredMsg != null && expiredMsg.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _showTopToast(expiredMsg, kind: _ToastKind.warning);
        }
      });
    }
    final inWidgetTest = WidgetsBinding.instance.runtimeType
        .toString()
        .contains('TestWidgetsFlutterBinding');
    if (!inWidgetTest && !widget.session.hasSavedServerUrl) {
      _discoverLan();
    }
  }

  void _showTopToast(
    String message, {
    _ToastKind kind = _ToastKind.info,
    Duration duration = const Duration(seconds: 4),
  }) {
    _toastTimer?.cancel();
    setState(() {
      _toastMessage = message;
      _toastKind = kind;
    });
    _toastTimer = Timer(duration, () {
      if (mounted) {
        setState(() => _toastMessage = null);
      }
    });
  }

  void _dismissToast() {
    _toastTimer?.cancel();
    setState(() => _toastMessage = null);
  }

  Future<void> _showLockoutDialog(String message) async {
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surfaceElevated,
        icon: const Icon(
          Icons.lock_clock_rounded,
          color: AppColors.danger,
          size: 36,
        ),
        title: const Text(
          '登录暂时受限',
          style: TextStyle(color: AppColors.textPrimary),
        ),
        content: Text(
          message,
          style: const TextStyle(color: AppColors.textSecondary, height: 1.5),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('我知道了'),
          ),
        ],
      ),
    );
  }

  void _handleRequestError(Object e) {
    if (e is ApiException && e.statusCode == 429) {
      _dismissToast();
      unawaited(_showLockoutDialog(e.message));
      return;
    }
    _showTopToast(e.toString(), kind: _ToastKind.error);
  }

  Future<void> _discoverLan() async {
    if (_discoveringLan) return;
    setState(() {
      _discoveringLan = true;
    });
    try {
      final list = await widget.session.discoverServers();
      if (!mounted) return;
      setState(() {
        _discoveredServers = list;
      });
      if (list.isEmpty) {
        _showTopToast(
          '未在局域网发现服务端（需同网段并开放 UDP 8091）',
          kind: _ToastKind.warning,
        );
      } else {
        _showTopToast(
          '已发现 ${list.length} 个局域网服务端，点击标签即可填入',
          kind: _ToastKind.success,
        );
      }
    } finally {
      if (mounted) {
        setState(() => _discoveringLan = false);
      }
    }
  }

  Future<void> _restoreLastUsername() async {
    final last = await widget.session.getLastSavedUsername();
    if (mounted && last != null && last.isNotEmpty) {
      _usernameController.text = last;
    }
  }

  @override
  void dispose() {
    _toastTimer?.cancel();
    _serverController.dispose();
    _usernameController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _probeServer() async {
    final url = _serverController.text.trim();
    if (url.isEmpty) {
      _showTopToast('请先输入服务器地址', kind: _ToastKind.warning);
      return;
    }

    setState(() {
      _checkingServer = true;
    });

    try {
      final needsSetup = await widget.session.checkServerAndNeedsSetup(url);
      if (!mounted) return;
      setState(() {
        _needsSetup = needsSetup;
      });
      _showTopToast(
        needsSetup
            ? '已连接服务，检测到首次部署：请创建管理员账号'
            : '服务器连接正常，请输入账号密码登录',
        kind: _ToastKind.success,
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _needsSetup = null;
      });
      _handleRequestError(e);
    } finally {
      if (mounted) {
        setState(() => _checkingServer = false);
      }
    }
  }

  Future<void> _submit() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;

    setState(() {
      _submitting = true;
    });

    try {
      final server = _serverController.text.trim();
      final needsSetup =
          _needsSetup ?? await widget.session.checkServerAndNeedsSetup(server);
      await widget.session.login(
        serverUrlInput: server,
        username: _usernameController.text.trim(),
        password: _passwordController.text,
        isSetup: needsSetup,
      );
    } catch (e) {
      if (!mounted) return;
      _handleRequestError(e);
    } finally {
      if (mounted) {
        setState(() => _submitting = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isSetup = _needsSetup == true;

    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          gradient: RadialGradient(
            center: Alignment(-0.4, -0.6),
            radius: 1.35,
            colors: [
              Color(0xFF16233B),
              AppColors.bg,
            ],
          ),
        ),
        child: Stack(
          fit: StackFit.expand,
          children: [
            Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Container(
                padding: const EdgeInsets.all(28),
                decoration: BoxDecoration(
                  color: AppColors.surface.withValues(alpha: 0.94),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: AppColors.borderStrong),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.5),
                      blurRadius: 32,
                      offset: const Offset(0, 16),
                    ),
                  ],
                ),
                child: Form(
                  key: _formKey,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          const BrandLogo(size: 52, borderRadius: 14),
                          const SizedBox(width: 14),
                          const Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '轻舟影院',
                                  style: TextStyle(
                                    fontSize: 22,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.textPrimary,
                                  ),
                                ),
                                SizedBox(height: 2),
                                Text(
                                  '连接 qingzhou-dock 私人媒体库',
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 24),
                      TextFormField(
                        controller: _serverController,
                        keyboardType: TextInputType.url,
                        textInputAction: TextInputAction.next,
                        decoration: const InputDecoration(
                          labelText: '服务器地址',
                          hintText: 'http://192.168.1.10:8090',
                          prefixIcon: Icon(Icons.dns_outlined),
                        ),
                        validator: (v) {
                          if (v == null || v.trim().isEmpty) {
                            return '请输入 qingzhou-dock 服务器地址';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          TextButton.icon(
                            style: TextButton.styleFrom(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 6,
                              ),
                              minimumSize: const Size(0, 32),
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            onPressed: _discoveringLan ? null : _discoverLan,
                            icon: SizedBox(
                              width: 16,
                              height: 16,
                              child: _discoveringLan
                                  ? const CircularProgressIndicator(
                                      strokeWidth: 2,
                                    )
                                  : const Icon(
                                      Icons.radar_rounded,
                                      size: 16,
                                    ),
                            ),
                            label: Text(
                              _discoveringLan ? '正在搜索局域网...' : '发现局域网服务',
                              style: const TextStyle(fontSize: 12),
                            ),
                          ),
                          TextButton.icon(
                            style: TextButton.styleFrom(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 6,
                              ),
                              minimumSize: const Size(0, 32),
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            onPressed: _checkingServer ? null : _probeServer,
                            icon: SizedBox(
                              width: 16,
                              height: 16,
                              child: _checkingServer
                                  ? const CircularProgressIndicator(
                                      strokeWidth: 2,
                                    )
                                  : const Icon(
                                      Icons.link_rounded,
                                      size: 16,
                                    ),
                            ),
                            label: Text(
                              _checkingServer ? '正在测试...' : '测试连接',
                              style: const TextStyle(fontSize: 12),
                            ),
                          ),
                        ],
                      ),
                      if (_discoveredServers.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final srv in _discoveredServers)
                              ActionChip(
                                avatar: Icon(
                                  Icons.dns_rounded,
                                  size: 16,
                                  color: srv.needsSetup
                                      ? AppColors.accentGold
                                      : AppColors.primary,
                                ),
                                label: Text(
                                  '${srv.hostname} · ${srv.url}${srv.needsSetup ? ' (待初始化)' : ''}',
                                  style: const TextStyle(fontSize: 12),
                                ),
                                onPressed: () {
                                  _serverController.text = srv.url;
                                  _probeServer();
                                },
                              ),
                          ],
                        ),
                      ],
                      const SizedBox(height: 16),
                      TextFormField(
                        controller: _usernameController,
                        textInputAction: TextInputAction.next,
                        decoration: InputDecoration(
                          labelText: isSetup ? '初始管理员用户名' : '用户名',
                          prefixIcon: const Icon(Icons.person_outline_rounded),
                        ),
                        validator: (v) {
                          if (v == null || v.trim().isEmpty) {
                            return '请输入用户名';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: 16),
                      TextFormField(
                        controller: _passwordController,
                        obscureText: _obscurePassword,
                        textInputAction: TextInputAction.done,
                        onFieldSubmitted: (_) => _submit(),
                        decoration: InputDecoration(
                          labelText: isSetup ? '密码（至少 6 位）' : '密码',
                          prefixIcon: const Icon(Icons.lock_outline_rounded),
                          suffixIcon: IconButton(
                            onPressed: () {
                              setState(() {
                                _obscurePassword = !_obscurePassword;
                              });
                            },
                            icon: Icon(
                              _obscurePassword
                                  ? Icons.visibility_outlined
                                  : Icons.visibility_off_outlined,
                            ),
                          ),
                        ),
                        validator: (v) {
                          if (v == null || v.isEmpty) {
                            return '请输入密码';
                          }
                          if (isSetup && v.length < 6) {
                            return '管理员密码至少需要 6 个字符';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: 22),
                      FilledButton(
                        onPressed: _submitting ? null : _submit,
                        child: _submitting
                            ? const SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2.2,
                                  color: Color(0xFF061325),
                                ),
                              )
                            : Text(isSetup ? '创建管理员并登录' : '登录影院'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        if (_toastMessage != null)
          Positioned(
            top: 12,
            left: 16,
            right: 16,
            child: SafeArea(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 480),
                  child: _LoginToastBanner(
                    message: _toastMessage!,
                    kind: _toastKind,
                    onDismiss: _dismissToast,
                  ),
                ),
              ),
            ),
          ),
      ],
    ),
    ),
    );
  }
}

class _LoginToastBanner extends StatelessWidget {
  const _LoginToastBanner({
    required this.message,
    required this.kind,
    required this.onDismiss,
  });

  final String message;
  final _ToastKind kind;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final Color accent;
    final IconData icon;
    switch (kind) {
      case _ToastKind.success:
        accent = AppColors.success;
        icon = Icons.check_circle_outline_rounded;
      case _ToastKind.warning:
        accent = AppColors.accentGold;
        icon = Icons.info_outline_rounded;
      case _ToastKind.error:
        accent = AppColors.danger;
        icon = Icons.error_outline_rounded;
      case _ToastKind.info:
        accent = AppColors.primary;
        icon = Icons.info_outline_rounded;
    }

    return Material(
      color: Colors.transparent,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: AppColors.surfaceElevated.withValues(alpha: 0.96),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: accent.withValues(alpha: 0.65)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.45),
              blurRadius: 18,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: accent, size: 18),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                message,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 13,
                ),
              ),
            ),
            const SizedBox(width: 6),
            InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: onDismiss,
              child: const Padding(
                padding: EdgeInsets.all(2),
                child: Icon(
                  Icons.close_rounded,
                  color: AppColors.textSecondary,
                  size: 16,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
