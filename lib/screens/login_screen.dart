import 'package:material_ui/material_ui.dart';

import '../services/lan_discovery.dart';
import '../state/session_controller.dart';
import '../theme/app_theme.dart';
import '../widgets/brand_logo.dart';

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
  bool _discoveryAttempted = false;
  bool _submitting = false;
  bool _obscurePassword = true;
  bool? _needsSetup;
  String? _serverStatusText;
  String? _errorMessage;
  List<DiscoveredServer> _discoveredServers = const [];

  @override
  void initState() {
    super.initState();
    _serverController = TextEditingController(text: widget.session.serverUrl);
    _restoreLastUsername();
    _errorMessage = widget.session.sessionExpiredMessage;
    final inWidgetTest = WidgetsBinding.instance.runtimeType
        .toString()
        .contains('TestWidgetsFlutterBinding');
    if (!inWidgetTest && !widget.session.hasSavedServerUrl) {
      _discoverLan(silent: true);
    }
  }

  Future<void> _discoverLan({bool silent = false}) async {
    if (_discoveringLan) return;
    setState(() {
      _discoveringLan = true;
      if (!silent) {
        _discoveryAttempted = true;
      }
    });
    try {
      final list = await widget.session.discoverServers();
      if (!mounted) return;
      setState(() {
        _discoveredServers = list;
        if (!silent) {
          _discoveryAttempted = true;
        }
      });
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
    _serverController.dispose();
    _usernameController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _probeServer() async {
    final url = _serverController.text.trim();
    if (url.isEmpty) {
      setState(() {
        _errorMessage = '请先输入服务器地址';
      });
      return;
    }

    setState(() {
      _checkingServer = true;
      _errorMessage = null;
      _serverStatusText ??= '正在测试服务器连接...';
    });

    try {
      final needsSetup = await widget.session.checkServerAndNeedsSetup(url);
      if (!mounted) return;
      setState(() {
        _needsSetup = needsSetup;
        _serverStatusText = needsSetup
            ? '已连接服务，检测到首次部署：请创建管理员账号'
            : '服务器连接正常，请输入账号密码登录';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _needsSetup = null;
        _serverStatusText = null;
        _errorMessage = e.toString();
      });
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
      _errorMessage = null;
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
      setState(() {
        _errorMessage = e.toString();
      });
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
        child: Center(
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
                              minimumSize: Size.zero,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            onPressed:
                                _discoveringLan ? null : () => _discoverLan(),
                            icon: _discoveringLan
                                ? const SizedBox(
                                    width: 14,
                                    height: 14,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Icon(
                                    Icons.radar_rounded,
                                    size: 16,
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
                              minimumSize: Size.zero,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            onPressed: _checkingServer ? null : _probeServer,
                            icon: _checkingServer
                                ? const SizedBox(
                                    width: 14,
                                    height: 14,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Icon(
                                    Icons.cable_rounded,
                                    size: 16,
                                  ),
                            label: Text(
                              _checkingServer ? '正在测试...' : '测试连接',
                              style: const TextStyle(fontSize: 12),
                            ),
                          ),
                        ],
                      ),
                      if (_discoveryAttempted &&
                          !_discoveringLan &&
                          _discoveredServers.isEmpty) ...[
                        const SizedBox(height: 4),
                        const Text(
                          '未发现服务端（需与服务端处于同一局域网并开放 UDP 8091）',
                          style: TextStyle(
                            color: AppColors.textMuted,
                            fontSize: 11,
                          ),
                        ),
                      ],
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
                      if (_serverStatusText != null) ...[
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Icon(
                              _checkingServer
                                  ? Icons.sync_rounded
                                  : Icons.check_circle_outline_rounded,
                              size: 16,
                              color: _checkingServer
                                  ? AppColors.textSecondary
                                  : AppColors.success,
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                _serverStatusText!,
                                style: TextStyle(
                                  color: _checkingServer
                                      ? AppColors.textSecondary
                                      : AppColors.success,
                                  fontSize: 12,
                                ),
                              ),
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
                      if (_errorMessage != null) ...[
                        const SizedBox(height: 14),
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: AppColors.danger.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: AppColors.danger.withValues(alpha: 0.4),
                            ),
                          ),
                          child: Row(
                            children: [
                              const Icon(
                                Icons.error_outline_rounded,
                                color: AppColors.danger,
                                size: 18,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  _errorMessage!,
                                  style: const TextStyle(
                                    color: AppColors.danger,
                                    fontSize: 13,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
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
      ),
    );
  }
}
