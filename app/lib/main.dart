
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:video_player/video_player.dart'; // Fallback iOS; Android usa Media3 nativo.

const String xtreamTestHost = 'http://gscloud.online:80';

const Color primaryBlue = Color(0xFF315EBD);
const Color backgroundColor = Color(0xFF080F20);
const Color cardColor = Color(0xFF111D33);
const Color borderColor = Color(0xFF263957);

// ============================================================
// MODELLI
// ============================================================

class XtreamCategory {
  final String id;
  final String name;

  const XtreamCategory({required this.id, required this.name});

  factory XtreamCategory.fromJson(Map<String, dynamic> json) {
    return XtreamCategory(
      id: '${json['category_id'] ?? json['id'] ?? ''}',
      name: '${json['category_name'] ?? json['name'] ?? 'Senza categoria'}',
    );
  }
}

class XtreamContent {
  final String id;
  final String name;
  final String image;
  final String categoryId;
  final String extension;
  final String plot;
  final String rating;
  final String type;
  final Map<String, dynamic> raw;

  const XtreamContent({
    required this.id,
    required this.name,
    required this.image,
    required this.categoryId,
    required this.extension,
    required this.plot,
    required this.rating,
    required this.type,
    required this.raw,
  });

  factory XtreamContent.fromJson(
    Map<String, dynamic> json,
    String type,
  ) {
    return XtreamContent(
      id: '${json['stream_id'] ?? json['series_id'] ?? json['id'] ?? ''}',
      name: '${json['name'] ?? json['title'] ?? 'Senza titolo'}',
      image: '${json['stream_icon'] ?? json['cover'] ?? json['cover_big'] ?? ''}',
      categoryId: '${json['category_id'] ?? ''}',
      extension: '${json['container_extension'] ?? 'mp4'}',
      plot: '${json['plot'] ?? json['description'] ?? ''}',
      rating: '${json['rating'] ?? ''}',
      type: type,
      raw: json,
    );
  }
}

// ============================================================
// SERVIZIO XTREAM
// ============================================================

class XtreamService {
  final String host;
  final String username;
  final String password;

  XtreamService({
    required this.host,
    required this.username,
    required this.password,
  });

  static XtreamService? current;

  String get baseHost {
    return host.trim().replaceAll(RegExp(r'/+$'), '');
  }

  Uri _apiUri([Map<String, String> extra = const {}]) {
    return Uri.parse('$baseHost/player_api.php').replace(
      queryParameters: {
        'username': username,
        'password': password,
        ...extra,
      },
    );
  }

  Future<dynamic> _request(Map<String, String> parameters) async {
    try {
      final response = await http
          .get(
            _apiUri(parameters),
            headers: const {'Accept': 'application/json'},
          )
          .timeout(const Duration(seconds: 25));

      if (response.statusCode != 200) {
        throw Exception('Errore HTTP ${response.statusCode}');
      }

      final decoded = jsonDecode(utf8.decode(response.bodyBytes));

      if (decoded is Map && decoded.containsKey('user_info')) {
        final userInfo = decoded['user_info'];
        if (userInfo is Map && '${userInfo['auth']}' == '0') {
          throw Exception('Username o password non validi.');
        }
      }

      return decoded;
    } on TimeoutException {
      throw Exception('Il server non risponde. Riprova più tardi.');
    } on FormatException {
      throw Exception('Risposta del server non valida.');
    } catch (e) {
      if (e is Exception) rethrow;
      throw Exception('Errore di connessione al server.');
    }
  }

  Future<void> authenticate() async {
    final result = await _request({});
    if (result is! Map || result['user_info'] is! Map) {
      throw Exception('Risposta di autenticazione non riconosciuta.');
    }

    final userInfo = result['user_info'];
    if ('${userInfo['auth']}' != '1') {
      throw Exception('Credenziali non valide o account non attivo.');
    }

    if ('${userInfo['status'] ?? 'Active'}'.toLowerCase() != 'active') {
      throw Exception('L’abbonamento non risulta attivo.');
    }
  }

  Future<List<dynamic>> _getList(String action) async {
    final result = await _request({'action': action});
    if (result is List) return result;
    return [];
  }

  Future<List<XtreamCategory>> getCategories(String type) async {
    final action = switch (type) {
      'Live TV' => 'get_live_categories',
      'Movies' => 'get_vod_categories',
      _ => 'get_series_categories',
    };

    final data = await _getList(action);
    return data
        .whereType<Map>()
        .map((e) => XtreamCategory.fromJson(
              Map<String, dynamic>.from(e),
            ))
        .toList();
  }

  Future<List<XtreamContent>> getContents(String type) async {
    final action = switch (type) {
      'Live TV' => 'get_live_streams',
      'Movies' => 'get_vod_streams',
      _ => 'get_series',
    };

    final data = await _getList(action);
    return data
        .whereType<Map>()
        .map((e) => XtreamContent.fromJson(
              Map<String, dynamic>.from(e),
              type,
            ))
        .toList();
  }

  Future<Map<String, dynamic>> getDetails(XtreamContent item) async {
    final action = item.type == 'Movies'
        ? 'get_vod_info'
        : 'get_series_info';

    final key = item.type == 'Movies' ? 'vod_id' : 'series_id';

    final result = await _request({
      'action': action,
      key: item.id,
    });

    if (result is Map) {
      return Map<String, dynamic>.from(result);
    }

    return {};
  }

  String getStreamUrl(XtreamContent item) {
    final section = switch (item.type) {
      'Live TV' => 'live',
      'Movies' => 'movie',
      _ => 'series',
    };

    final extension = item.type == 'Live TV'
        ? 'ts'
        : item.extension.isEmpty
            ? 'mp4'
            : item.extension;

    return '$baseHost/$section/$username/$password/${item.id}.$extension';
  }

  Future<void> refreshAll({
    required Function(String section, int progress) onProgress,
  }) async {
    await getCategories('Live TV');
    await getContents('Live TV');
    onProgress('Live TV', 100);

    await getCategories('Movies');
    await getContents('Movies');
    onProgress('Movies', 100);

    await getCategories('Series');
    await getContents('Series');
    onProgress('Series', 100);
  }
}

// ============================================================
// APP
// ============================================================

void main() {
  runApp(const GSCloudApp());
}

class GSCloudApp extends StatelessWidget {
  const GSCloudApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'GSCloud',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: backgroundColor,
        colorScheme: const ColorScheme.dark(
          primary: primaryBlue,
          surface: cardColor,
        ),
        useMaterial3: true,
      ),
      home: const ActivationPage(),
    );
  }
}

// ============================================================
// ATTIVAZIONE
// ============================================================

class ActivationPage extends StatefulWidget {
  const ActivationPage({super.key});

  @override
  State<ActivationPage> createState() => _ActivationPageState();
}

class _ActivationPageState extends State<ActivationPage> {
  final codeController = TextEditingController();

  @override
  void dispose() {
    codeController.dispose();
    super.dispose();
  }

  void continueToCredentials() {
    if (codeController.text.length != 4) {
      showMessage(context, 'Inserisci un codice di 4 cifre.');
      return;
    }

    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const CredentialsPage()),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 28),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const GSCloudLogo(),
                const SizedBox(height: 65),
                const Text(
                  'Codice:',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: codeController,
                  keyboardType: TextInputType.number,
                  textAlign: TextAlign.center,
                  maxLength: 4,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(4),
                  ],
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 24,
                    letterSpacing: 12,
                    fontWeight: FontWeight.bold,
                  ),
                  decoration: inputDecoration(hint: '0000')
                      .copyWith(counterText: ''),
                ),
                const SizedBox(height: 28),
                PrimaryButton(
                  text: 'Continua',
                  onPressed: continueToCredentials,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ============================================================
// LOGIN XTREAM
// ============================================================

class CredentialsPage extends StatefulWidget {
  const CredentialsPage({super.key});

  @override
  State<CredentialsPage> createState() => _CredentialsPageState();
}

class _CredentialsPageState extends State<CredentialsPage> {
  final usernameController = TextEditingController();
  final passwordController = TextEditingController();

  bool passwordVisible = false;
  bool loading = false;

  @override
  void dispose() {
    usernameController.dispose();
    passwordController.dispose();
    super.dispose();
  }

  Future<void> login() async {
    if (usernameController.text.trim().isEmpty ||
        passwordController.text.isEmpty) {
      showMessage(context, 'Inserisci Username e Password.');
      return;
    }

    setState(() => loading = true);

    final service = XtreamService(
      host: xtreamTestHost,
      username: usernameController.text.trim(),
      password: passwordController.text,
    );

    try {
      await service.authenticate();

      if (!mounted) return;

      XtreamService.current = service;

      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (_) => const HomePage()),
      );
    } catch (e) {
      if (mounted) {
        showMessage(context, e.toString().replaceFirst('Exception: ', ''));
      }
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 28),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const GSCloudLogo(),
                const SizedBox(height: 65),
                const Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'Username',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: usernameController,
                  textInputAction: TextInputAction.next,
                  style: const TextStyle(color: Colors.white, fontSize: 15),
                  decoration: inputDecoration(hint: 'Username'),
                ),
                const SizedBox(height: 22),
                const Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'Password',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: passwordController,
                  obscureText: !passwordVisible,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => login(),
                  style: const TextStyle(color: Colors.white, fontSize: 15),
                  decoration: inputDecoration(hint: 'Password').copyWith(
                    suffixIcon: IconButton(
                      onPressed: () {
                        setState(() => passwordVisible = !passwordVisible);
                      },
                      icon: Icon(
                        passwordVisible
                            ? Icons.visibility_off
                            : Icons.visibility,
                        color: Colors.white54,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 32),
                PrimaryButton(
                  text: loading ? 'Verifica in corso...' : 'Accedi',
                  onPressed: loading ? () {} : login,
                ),
                if (loading) ...[
                  const SizedBox(height: 18),
                  const CircularProgressIndicator(color: primaryBlue),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ============================================================
// HOME
// ============================================================

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  bool isRefreshing = false;

  void openMedia(String type) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => CategoryPage(mediaType: type),
      ),
    );
  }

  Future<void> refreshAllContent() async {
    if (isRefreshing) return;

    setState(() => isRefreshing = true);

    await Navigator.push(
      context,
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => const RefreshPage(),
      ),
    );

    if (mounted) setState(() => isRefreshing = false);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: backgroundColor,
        elevation: 0,
        toolbarHeight: 72,
        title: const GSCloudLogoSmall(),
        actions: [
          InkWell(
            onTap: isRefreshing ? null : refreshAllContent,
            borderRadius: BorderRadius.circular(12),
            child: const Padding(
              padding: EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.refresh_rounded, color: primaryBlue, size: 27),
                  SizedBox(height: 3),
                  Text(
                    'Ricarica contenuti',
                    style: TextStyle(color: Colors.white70, fontSize: 9),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              children: [
                const GSCloudLogo(),
                const SizedBox(height: 45),
                HomeMenuCard(
                  icon: Icons.live_tv_rounded,
                  title: 'Live TV',
                  description: 'Guarda i tuoi canali televisivi',
                  onTap: () => openMedia('Live TV'),
                ),
                const SizedBox(height: 15),
                HomeMenuCard(
                  icon: Icons.movie_creation_outlined,
                  title: 'Movies',
                  description: 'Scopri film e novità',
                  onTap: () => openMedia('Movies'),
                ),
                const SizedBox(height: 15),
                HomeMenuCard(
                  icon: Icons.video_library_outlined,
                  title: 'Series',
                  description: 'Le tue serie televisive',
                  onTap: () => openMedia('Series'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ============================================================
// AGGIORNAMENTO CONTENUTI REALE
// ============================================================

class RefreshPage extends StatefulWidget {
  const RefreshPage({super.key});

  @override
  State<RefreshPage> createState() => _RefreshPageState();
}

class _RefreshPageState extends State<RefreshPage> {
  double liveProgress = 0;
  double moviesProgress = 0;
  double seriesProgress = 0;

  String currentStatus = 'Preparazione aggiornamento...';
  bool completed = false;
  String? error;

  @override
  void initState() {
    super.initState();
    startRefresh();
  }

  Future<void> startRefresh() async {
    final service = XtreamService.current;

    if (service == null) {
      setState(() => error = 'Sessione non disponibile. Effettua nuovamente il login.');
      return;
    }

    try {
      await service.refreshAll(
        onProgress: (section, progress) {
          if (!mounted) return;

          setState(() {
            currentStatus = 'Aggiornamento $section...';

            if (section == 'Live TV') {
              liveProgress = progress / 100;
            } else if (section == 'Movies') {
              moviesProgress = progress / 100;
            } else {
              seriesProgress = progress / 100;
            }
          });
        },
      );

      if (!mounted) return;

      setState(() {
        completed = true;
        currentStatus = 'Tutti i contenuti sono aggiornati!';
      });

      await Future.delayed(const Duration(milliseconds: 1200));

      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (!mounted) return;

      setState(() {
        error = e.toString().replaceFirst('Exception: ', '');
        currentStatus = 'Aggiornamento non completato';
      });
    }
  }

  Widget progressCard({
    required String title,
    required IconData icon,
    required double progress,
  }) {
    final percentage = (progress * 100).round();

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 43,
                height: 43,
                decoration: BoxDecoration(
                  color: primaryBlue.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, color: primaryBlue, size: 23),
              ),
              const SizedBox(width: 13),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              Text(
                '$percentage%',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
          const SizedBox(height: 17),
          ClipRRect(
            borderRadius: BorderRadius.circular(20),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 9,
              backgroundColor: borderColor,
              valueColor: const AlwaysStoppedAnimation<Color>(primaryBlue),
            ),
          ),
          const SizedBox(height: 10),
          Text(
            progress >= 1 ? 'Completato' : 'In attesa',
            style: TextStyle(
              color: progress >= 1
                  ? const Color(0xFF69D69B)
                  : Colors.white54,
              fontSize: 11,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: backgroundColor,
        elevation: 0,
        automaticallyImplyLeading: false,
        title: const GSCloudLogoSmall(),
        actions: [
          IconButton(
            onPressed: () => Navigator.pop(context),
            icon: const Icon(Icons.close, color: Colors.white70),
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 22),
            child: Column(
              children: [
                const SizedBox(height: 25),
                const Icon(Icons.cloud_sync_rounded, size: 58, color: primaryBlue),
                const SizedBox(height: 18),
                const Text(
                  'AGGIORNAMENTO CONTENUTI',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 17,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 1.2,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  currentStatus,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white54, fontSize: 12),
                ),
                const SizedBox(height: 35),
                progressCard(
                  title: 'LIVE TV',
                  icon: Icons.live_tv_rounded,
                  progress: liveProgress,
                ),
                const SizedBox(height: 16),
                progressCard(
                  title: 'MOVIES',
                  icon: Icons.movie_creation_outlined,
                  progress: moviesProgress,
                ),
                const SizedBox(height: 16),
                progressCard(
                  title: 'SERIES',
                  icon: Icons.video_library_outlined,
                  progress: seriesProgress,
                ),
                const SizedBox(height: 25),
                if (error != null)
                  Column(
                    children: [
                      const Icon(Icons.error_outline, color: Colors.redAccent, size: 38),
                      const SizedBox(height: 10),
                      Text(
                        error!,
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Colors.redAccent, fontSize: 12),
                      ),
                      const SizedBox(height: 18),
                      PrimaryButton(
                        text: 'Chiudi',
                        onPressed: () => Navigator.pop(context),
                      ),
                    ],
                  )
                else if (completed)
                  const Column(
                    children: [
                      Icon(Icons.check_circle_rounded, color: Color(0xFF69D69B), size: 42),
                      SizedBox(height: 10),
                      Text(
                        'Aggiornamento completato',
                        style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                      ),
                    ],
                  )
                else
                  const CircularProgressIndicator(color: primaryBlue, strokeWidth: 2.5),
                const SizedBox(height: 30),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ============================================================
// CATEGORIE
// ============================================================

class CategoryPage extends StatefulWidget {
  final String mediaType;

  const CategoryPage({super.key, required this.mediaType});

  @override
  State<CategoryPage> createState() => _CategoryPageState();
}

class _CategoryPageState extends State<CategoryPage> {
  List<XtreamCategory> categories = [];
  bool loading = true;
  String? error;

  @override
  void initState() {
    super.initState();
    loadCategories();
  }

  Future<void> loadCategories() async {
    try {
      final service = XtreamService.current;
      if (service == null) throw Exception('Sessione non disponibile.');

      final result = await service.getCategories(widget.mediaType);

      if (!mounted) return;
      setState(() {
        categories = result;
        loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        error = e.toString().replaceFirst('Exception: ', '');
        loading = false;
      });
    }
  }

  IconData get categoryIcon {
    if (widget.mediaType == 'Live TV') return Icons.live_tv_rounded;
    if (widget.mediaType == 'Movies') return Icons.movie_outlined;
    return Icons.video_library_outlined;
  }

  void openCategory(XtreamCategory? category) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ContentPage(
          mediaType: widget.mediaType,
          category: category,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: GSCloudAppBar(title: widget.mediaType),
      body: SafeArea(
        child: loading
            ? const Center(child: CircularProgressIndicator(color: primaryBlue))
            : error != null
                ? ErrorView(message: error!, onRetry: loadCategories)
                : ListView(
                    padding: const EdgeInsets.fromLTRB(18, 12, 18, 24),
                    children: [
                      CategoryTile(
                        title: widget.mediaType == 'Live TV'
                            ? 'Tutti i canali'
                            : widget.mediaType == 'Movies'
                                ? 'Tutti i film'
                                : 'Tutte le serie',
                        icon: categoryIcon,
                        onTap: () => openCategory(null),
                      ),
                      const SizedBox(height: 12),
                      const Text(
                        'CATEGORIE',
                        style: TextStyle(
                          color: Colors.white54,
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 1.5,
                        ),
                      ),
                      const SizedBox(height: 12),
                      ...categories.map(
                        (category) => CategoryTile(
                          title: category.name,
                          icon: categoryIcon,
                          onTap: () => openCategory(category),
                        ),
                      ),
                      if (categories.isEmpty)
                        const EmptySection(
                          icon: Icons.folder_open,
                          title: 'Nessuna categoria',
                          description: 'Il server non ha restituito categorie.',
                        ),
                    ],
                  ),
      ),
    );
  }
}

// ============================================================
// CONTENUTI
// ============================================================

class ContentPage extends StatefulWidget {
  final String mediaType;
  final XtreamCategory? category;

  const ContentPage({
    super.key,
    required this.mediaType,
    required this.category,
  });

  @override
  State<ContentPage> createState() => _ContentPageState();
}

class _ContentPageState extends State<ContentPage> {
  List<XtreamContent> contents = [];
  bool loading = true;
  String? error;
  XtreamContent? selectedChannel;
  bool playerFullscreen = false;

  bool get isLive => widget.mediaType == 'Live TV';

  @override
  void initState() {
    super.initState();
    loadContents();
  }

  Future<void> loadContents() async {
    try {
      final service = XtreamService.current;
      if (service == null) throw Exception('Sessione non disponibile.');

      final result = await service.getContents(widget.mediaType);
      final filtered = widget.category == null
          ? result
          : result.where((item) => item.categoryId == widget.category!.id).toList();

      if (!mounted) return;
      setState(() {
        contents = filtered;
        loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        error = e.toString().replaceFirst('Exception: ', '');
        loading = false;
      });
    }
  }

  @override
  void dispose() {
    SystemChrome.setPreferredOrientations(const [DeviceOrientation.portraitUp]);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final title = widget.category?.name ??
        (widget.mediaType == 'Live TV'
            ? 'Tutti i canali'
            : widget.mediaType == 'Movies'
                ? 'Tutti i film'
                : 'Tutte le serie');

    return Scaffold(
      appBar: playerFullscreen ? null : GSCloudAppBar(title: title),
      body: SafeArea(
        child: loading
            ? const Center(child: CircularProgressIndicator(color: primaryBlue))
            : error != null
                ? ErrorView(message: error!, onRetry: loadContents)
                : isLive
                    ? buildLiveContent()
                    : buildGridContent(),
      ),
    );
  }

  Future<void> setLiveFullscreen(bool value) async {
    if (!mounted) return;
    setState(() => playerFullscreen = value);
    await SystemChrome.setPreferredOrientations(
      value
          ? const [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]
          : const [DeviceOrientation.portraitUp],
    );
    await SystemChrome.setEnabledSystemUIMode(
      value ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge,
    );
  }

  Widget buildLiveContent() {
    return LayoutBuilder(
      builder: (context, constraints) {
        final playerHeight = playerFullscreen
            ? constraints.maxHeight
            : constraints.maxWidth * 9 / 16;

        return Column(
          children: [
            if (selectedChannel != null)
              SizedBox(
                width: double.infinity,
                height: playerHeight,
                child: VideoPlayerPanel(
                  key: ValueKey('live-${selectedChannel!.id}'),
                  item: selectedChannel!,
                  fullscreen: playerFullscreen,
                  onEnterFullscreen: () => setLiveFullscreen(true),
                  onExitFullscreen: () => setLiveFullscreen(false),
                ),
              ),
            if (!playerFullscreen) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 18, 18, 10),
                child: Row(
                  children: [
                    const Text(
                      'CANALI',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        letterSpacing: 1.4,
                      ),
                    ),
                    const Spacer(),
                    Text(
                      '${contents.length} canali',
                      style: const TextStyle(color: Colors.white54, fontSize: 11),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: contents.isEmpty
                    ? const EmptySection(
                        icon: Icons.live_tv,
                        title: 'Nessun canale',
                        description: 'Non sono stati trovati canali in questa categoria.',
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
                        itemCount: contents.length,
                        itemBuilder: (context, index) {
                          final item = contents[index];
                          return ChannelTile(
                            name: item.name,
                            image: item.image,
                            selected: selectedChannel?.id == item.id,
                            onTap: () {
                              setState(() => selectedChannel = item);
                            },
                          );
                        },
                      ),
              ),
            ],
          ],
        );
      },
    );
  }

  Widget buildGridContent() {
    if (contents.isEmpty) {
      return EmptySection(
        icon: widget.mediaType == 'Movies'
            ? Icons.movie_outlined
            : Icons.video_library_outlined,
        title: 'Nessun contenuto',
        description: 'Il server non ha restituito contenuti per questa categoria.',
      );
    }

    return GridView.builder(
      padding: const EdgeInsets.all(14),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        childAspectRatio: 0.62,
        crossAxisSpacing: 13,
        mainAxisSpacing: 15,
      ),
      itemCount: contents.length,
      itemBuilder: (context, index) {
        final item = contents[index];

        return InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () {
            Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => DetailsPage(item: item),
              ),
            );
          },
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    width: double.infinity,
                    color: cardColor,
                    child: item.image.isNotEmpty
                        ? Image.network(
                            item.image,
                            fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) => const PosterPlaceholder(),
                          )
                        : const PosterPlaceholder(),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                item.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (item.rating.isNotEmpty)
                Text(
                  '★ ${item.rating}',
                  style: const TextStyle(color: Colors.amber, fontSize: 10),
                ),
            ],
          ),
        );
      },
    );
  }
}

// ============================================================
// DETTAGLI FILM E SERIE
// ============================================================

class DetailsPage extends StatefulWidget {
  final XtreamContent item;

  const DetailsPage({super.key, required this.item});

  @override
  State<DetailsPage> createState() => _DetailsPageState();
}


class _DetailsPageState extends State<DetailsPage> {
  bool loading = true;
  String plot = '';
  String? error;

  // Mantiene l'ordine delle stagioni e degli episodi restituito da Xtream.
  final List<String> seasonKeys = [];
  final Map<String, String> seasonLabels = {};
  final Map<String, List<Map<String, dynamic>>> episodesBySeason = {};
  String? selectedSeason;

  @override
  void initState() {
    super.initState();
    loadDetails();
  }

  Future<void> loadDetails() async {
    try {
      final service = XtreamService.current;
      if (service == null) throw Exception('Sessione non disponibile.');

      final details = await service.getDetails(widget.item);
      String description = '';

      final info = details['info'];
      if (info is Map) {
        description = '${info['plot'] ?? info['description'] ?? ''}';
      }

      if (widget.item.type == 'Series') {
        final episodeData = details['episodes'];

        // La mappa Xtream usa la chiave come numero della stagione.
        if (episodeData is Map) {
          for (final entry in episodeData.entries) {
            final seasonKey = '${entry.key}';
            final seasonEpisodes = entry.value;
            if (seasonEpisodes is List) {
              episodesBySeason[seasonKey] = seasonEpisodes
                  .whereType<Map>()
                  .map((episode) => Map<String, dynamic>.from(episode))
                  .toList();
            }
          }
        }

        // Se disponibile, rispetta nomi e ordine dell'elenco stagioni del server.
        final serverSeasons = details['seasons'];
        if (serverSeasons is List) {
          for (final season in serverSeasons.whereType<Map>()) {
            final seasonNumber = season['season_number'] ??
                season['season'] ??
                season['name'];
            if (seasonNumber == null) continue;

            final key = '$seasonNumber';
            if (!episodesBySeason.containsKey(key) ||
                seasonKeys.contains(key)) {
              continue;
            }

            final serverName = '${season['name'] ?? ''}'.trim();
            seasonLabels[key] =
                serverName.isNotEmpty ? serverName : 'Stagione $key';
            seasonKeys.add(key);
          }
        }

        // Aggiunge eventuali chiavi presenti in episodes ma non in seasons.
        for (final key in episodesBySeason.keys) {
          if (!seasonKeys.contains(key)) {
            seasonKeys.add(key);
            seasonLabels[key] = 'Stagione $key';
          }
        }

        if (seasonKeys.isNotEmpty) {
          selectedSeason = seasonKeys.first;
        }
      }

      if (!mounted) return;
      setState(() {
        plot = description;
        loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        error = e.toString().replaceFirst('Exception: ', '');
        loading = false;
      });
    }
  }

  Future<void> selectSeason() async {
    if (seasonKeys.isEmpty) return;

    final chosenSeason = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: cardColor,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 18, 18, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'SELEZIONA STAGIONE',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 1.1,
                  ),
                ),
                const SizedBox(height: 12),
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: seasonKeys.length,
                    separatorBuilder: (_, __) =>
                        const Divider(color: borderColor, height: 1),
                    itemBuilder: (_, index) {
                      final key = seasonKeys[index];
                      final isSelected = key == selectedSeason;
                      final count = episodesBySeason[key]?.length ?? 0;

                      return ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          seasonLabels[key] ?? 'Stagione $key',
                          style: TextStyle(
                            color: isSelected ? Colors.white : Colors.white70,
                            fontWeight: isSelected
                                ? FontWeight.bold
                                : FontWeight.normal,
                          ),
                        ),
                        subtitle: Text(
                          '$count ${count == 1 ? 'episodio' : 'episodi'}',
                          style: const TextStyle(color: Colors.white54),
                        ),
                        trailing: isSelected
                            ? const Icon(Icons.check_circle, color: primaryBlue)
                            : const Icon(
                                Icons.chevron_right,
                                color: Colors.white54,
                              ),
                        onTap: () => Navigator.pop(sheetContext, key),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );

    if (!mounted || chosenSeason == null) return;
    setState(() => selectedSeason = chosenSeason);
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final selectedEpisodes = selectedSeason == null
        ? <Map<String, dynamic>>[]
        : episodesBySeason[selectedSeason] ?? <Map<String, dynamic>>[];

    return Scaffold(
      appBar: GSCloudAppBar(title: item.name),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(18),
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: Container(
                height: 270,
                color: cardColor,
                child: item.image.isEmpty
                    ? const PosterPlaceholder()
                    : Image.network(
                        item.image,
                        fit: BoxFit.contain,
                        errorBuilder: (_, __, ___) => const PosterPlaceholder(),
                      ),
              ),
            ),
            if (item.type == 'Series') ...[
              const SizedBox(height: 12),
              if (loading)
                const Center(
                  child: CircularProgressIndicator(color: primaryBlue),
                )
              else if (seasonKeys.isNotEmpty)
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: selectSeason,
                    icon: const Icon(Icons.video_library_outlined),
                    label: Text(
                      selectedSeason == null
                          ? 'Seleziona stagione'
                          : (seasonLabels[selectedSeason] ??
                              'Stagione $selectedSeason'),
                    ),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      side: const BorderSide(color: primaryBlue),
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                )
              else if (error == null)
                const Text(
                  'Nessuna stagione disponibile.',
                  style: TextStyle(color: Colors.white54),
                ),
            ],
            const SizedBox(height: 20),
            Text(
              item.name,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 22,
                fontWeight: FontWeight.bold,
              ),
            ),
            if (item.rating.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                '★ ${item.rating}',
                style: const TextStyle(color: Colors.amber),
              ),
            ],
            const SizedBox(height: 18),
            const Text(
              'TRAMA',
              style: TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.bold,
                letterSpacing: 1.2,
              ),
            ),
            const SizedBox(height: 8),
            if (loading)
              const Center(child: CircularProgressIndicator(color: primaryBlue))
            else if (error != null)
              Text(error!, style: const TextStyle(color: Colors.redAccent))
            else
              Text(
                plot.isEmpty ? 'Trama non disponibile.' : plot,
                style: const TextStyle(color: Colors.white70, height: 1.5),
              ),
            if (item.type == 'Series') ...[
              const SizedBox(height: 24),
              const Text(
                'EPISODI',
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 1.2,
                ),
              ),
              const SizedBox(height: 10),
              if (!loading && error == null && selectedEpisodes.isEmpty)
                const Text(
                  'Nessun episodio disponibile per questa stagione.',
                  style: TextStyle(color: Colors.white54),
                ),
              ...selectedEpisodes.map((episode) {
                final name =
                    '${episode['title'] ?? episode['name'] ?? 'Episodio'}';
                final id = '${episode['id'] ?? ''}';
                final extension =
                    '${episode['container_extension'] ?? 'mp4'}';

                return EpisodeTile(
                  name: name,
                  onTap: () {
                    final service = XtreamService.current;
                    if (service == null || id.isEmpty) return;

                    final url = '${service.baseHost}/series/'
                        '${service.username}/${service.password}/$id.$extension';

                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => StandalonePlayerPage(
                          title: name,
                          url: url,
                        ),
                      ),
                    );
                  },
                );
              }),
            ] else ...[
              const SizedBox(height: 24),
              PrimaryButton(
                text: 'Riproduci film',
                onPressed: () {
                  final service = XtreamService.current;
                  if (service == null) return;

                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => StandalonePlayerPage(
                        title: item.name,
                        url: service.getStreamUrl(item),
                      ),
                    ),
                  );
                },
              ),
            ],
          ],
        ),
      ),
    );
  }
}

// ============================================================
// PLAYER VIDEO
// ============================================================

class VideoPlayerPanel extends StatelessWidget {
  final XtreamContent item;
  final bool fullscreen;
  final VoidCallback onEnterFullscreen;
  final VoidCallback onExitFullscreen;

  const VideoPlayerPanel({
    super.key,
    required this.item,
    required this.fullscreen,
    required this.onEnterFullscreen,
    required this.onExitFullscreen,
  });

  @override
  Widget build(BuildContext context) {
    final service = XtreamService.current;
    if (service == null) return const SizedBox.shrink();
    return StandalonePlayerView(
      title: item.name,
      url: service.getStreamUrl(item),
      fullscreen: fullscreen,
      onEnterFullscreen: onEnterFullscreen,
      onExitFullscreen: onExitFullscreen,
    );
  }
}

class StandalonePlayerPage extends StatefulWidget {
  final String title;
  final String url;

  const StandalonePlayerPage({
    super.key,
    required this.title,
    required this.url,
  });

  @override
  State<StandalonePlayerPage> createState() => _StandalonePlayerPageState();
}

class _StandalonePlayerPageState extends State<StandalonePlayerPage> {
  bool fullscreen = false;

  Future<void> setFullscreen(bool value) async {
    if (!mounted) return;
    setState(() => fullscreen = value);
    await SystemChrome.setPreferredOrientations(
      value
          ? const [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]
          : const [DeviceOrientation.portraitUp],
    );
    await SystemChrome.setEnabledSystemUIMode(
      value ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge,
    );
  }

  @override
  void dispose() {
    SystemChrome.setPreferredOrientations(const [DeviceOrientation.portraitUp]);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: fullscreen ? null : GSCloudAppBar(title: widget.title),
      body: Center(
        child: ConstrainedBox(
          constraints: fullscreen ? const BoxConstraints.expand() : const BoxConstraints(),
          child: StandalonePlayerView(
            title: widget.title,
            url: widget.url,
            fullscreen: fullscreen,
            onEnterFullscreen: () => setFullscreen(true),
            onExitFullscreen: () => setFullscreen(false),
          ),
        ),
      ),
    );
  }
}

class StandalonePlayerView extends StatefulWidget {
  final String title;
  final String url;
  final bool fullscreen;
  final VoidCallback onEnterFullscreen;
  final VoidCallback onExitFullscreen;

  const StandalonePlayerView({
    super.key,
    required this.title,
    required this.url,
    required this.fullscreen,
    required this.onEnterFullscreen,
    required this.onExitFullscreen,
  });

  @override
  State<StandalonePlayerView> createState() => _StandalonePlayerViewState();
}

class _StandalonePlayerViewState extends State<StandalonePlayerView> {
  VideoPlayerController? controller;
  bool loading = true;
  String? error;
  bool controlsVisible = true;
  Timer? controlsTimer;

  void showControls() {
    if (!mounted) return;
    setState(() => controlsVisible = true);
    controlsTimer?.cancel();
    controlsTimer = Timer(const Duration(seconds: 5), () {
      if (mounted) setState(() => controlsVisible = false);
    });
  }

  void handlePlayerTap() {
    if (!widget.fullscreen) {
      widget.onEnterFullscreen();
    }
    showControls();
  }

  Future<void> seekBy(Duration offset) async {
    final activeController = controller;
    if (activeController == null || !activeController.value.isInitialized) return;
    final target = activeController.value.position + offset;
    final duration = activeController.value.duration;
    final bounded = target < Duration.zero
        ? Duration.zero
        : target > duration
            ? duration
            : target;
    await activeController.seekTo(bounded);
  }

  Future<void> togglePlayback() async {
    final activeController = controller;
    if (activeController == null) return;
    if (activeController.value.isPlaying) {
      await activeController.pause();
    } else {
      await activeController.play();
    }
    if (mounted) setState(() {});
  }

  String _safeDiagnostic(Object exception) {
    var message = exception.toString();
    message = message.replaceAll(widget.url, '[URL STREAM OSCURATO]');
    final service = XtreamService.current;
    if (service != null) {
      if (service.username.isNotEmpty) {
        message = message.replaceAll(service.username, '[USERNAME]');
      }
      if (service.password.isNotEmpty) {
        message = message.replaceAll(service.password, '[PASSWORD]');
      }
    }
    return message;
  }

  @override
  void initState() {
    super.initState();
    if (defaultTargetPlatform != TargetPlatform.android) initializePlayer();
  }

  Future<void> initializePlayer() async {
    try {
      final videoController = VideoPlayerController.networkUrl(Uri.parse(widget.url));
      controller = videoController;
      await videoController.initialize();
      await videoController.setLooping(false);
      await videoController.play();
      if (mounted) setState(() => loading = false);
    } catch (exception) {
      final playerError = controller?.value.errorDescription;
      final diagnostic = _safeDiagnostic(
        playerError != null && playerError.isNotEmpty ? playerError : exception,
      );
      debugPrint('GSCloud PLAYER ERROR (${exception.runtimeType}): $diagnostic');
      if (mounted) {
        setState(() {
          loading = false;
          error = 'Impossibile riprodurre questo flusso video.\n\nDettaglio tecnico: $diagnostic';
        });
      }
    }
  }

  @override
  void dispose() {
    controlsTimer?.cancel();
    controller?.dispose();
    super.dispose();
  }

  Widget buildBackButton() {
    return Positioned(
      top: 8,
      left: 8,
      child: SafeArea(
        child: Material(
          color: Colors.black54,
          shape: const CircleBorder(),
          child: IconButton(
            tooltip: 'Torna indietro',
            onPressed: widget.onExitFullscreen,
            icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (defaultTargetPlatform == TargetPlatform.android) {
      final nativePlayer = AndroidView(
        viewType: 'gscloud/media3_player',
        creationParams: <String, String>{'url': widget.url, 'title': widget.title},
        creationParamsCodec: const StandardMessageCodec(),
      );
      final nativeStack = Stack(
        fit: StackFit.expand,
        children: [
          Listener(
            behavior: HitTestBehavior.translucent,
            onPointerDown: (_) {
              if (widget.fullscreen) {
                showControls();
              } else {
                widget.onEnterFullscreen();
                showControls();
              }
            },
            child: nativePlayer,
          ),
          if (widget.fullscreen && controlsVisible) buildBackButton(),
        ],
      );
      return widget.fullscreen
          ? SizedBox.expand(child: nativeStack)
          : AspectRatio(aspectRatio: 16 / 9, child: nativeStack);
    }

    final fallbackStack = Stack(
      fit: StackFit.expand,
      children: [
        Center(
          child: loading
              ? const CircularProgressIndicator(color: primaryBlue)
              : error != null
                  ? Padding(
                      padding: const EdgeInsets.all(20),
                      child: Text(error!, textAlign: TextAlign.center,
                          style: const TextStyle(color: Colors.white70)),
                    )
                  : controller != null && controller!.value.isInitialized
                      ? VideoPlayer(controller!)
                      : const Icon(Icons.live_tv_rounded, color: primaryBlue, size: 45),
        ),
        if (widget.fullscreen && controlsVisible) buildBackButton(),
        if (controller != null && controller!.value.isInitialized && controlsVisible)
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: Container(
              color: Colors.black54,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  VideoProgressIndicator(
                    controller!, allowScrubbing: true,
                    colors: const VideoProgressColors(
                      playedColor: primaryBlue,
                      bufferedColor: Colors.white38,
                      backgroundColor: Colors.white12,
                    ),
                  ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      IconButton(
                        onPressed: () => seekBy(const Duration(seconds: -10)),
                        icon: const Icon(Icons.replay_10, color: Colors.white),
                      ),
                      IconButton(
                        onPressed: togglePlayback,
                        icon: Icon(controller!.value.isPlaying
                            ? Icons.pause_circle : Icons.play_circle,
                            color: Colors.white, size: 34),
                      ),
                      IconButton(
                        onPressed: () => seekBy(const Duration(seconds: 10)),
                        icon: const Icon(Icons.forward_10, color: Colors.white),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
      ],
    );

    final player = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: handlePlayerTap,
      child: Container(color: Colors.black, child: fallbackStack),
    );
    return widget.fullscreen ? SizedBox.expand(child: player) : AspectRatio(aspectRatio: 16 / 9, child: player);
  }
}

// ============================================================
// WIDGET GRAFICI
// ============================================================

class GSCloudAppBar extends StatelessWidget implements PreferredSizeWidget {
  final String title;

  const GSCloudAppBar({super.key, required this.title});

  @override
  Size get preferredSize => const Size.fromHeight(62);

  @override
  Widget build(BuildContext context) {
    return AppBar(
      backgroundColor: backgroundColor,
      elevation: 0,
      leading: IconButton(
        icon: const Icon(
          Icons.arrow_back_ios_new_rounded,
          color: Colors.white,
          size: 20,
        ),
        onPressed: () => Navigator.pop(context),
      ),
      title: Text(
        title,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 17,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }
}

class HomeMenuCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String description;
  final VoidCallback onTap;

  const HomeMenuCard({
    super.key,
    required this.icon,
    required this.title,
    required this.description,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: cardColor,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: borderColor),
          ),
          child: Row(
            children: [
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  color: primaryBlue.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(icon, color: primaryBlue, size: 27),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 17,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      description,
                      style: const TextStyle(color: Colors.white54, fontSize: 11),
                    ),
                  ],
                ),
              ),
              const Icon(
                Icons.arrow_forward_ios_rounded,
                color: Colors.white38,
                size: 16,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class CategoryTile extends StatelessWidget {
  final String title;
  final IconData icon;
  final VoidCallback onTap;

  const CategoryTile({
    super.key,
    required this.title,
    required this.icon,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: borderColor),
      ),
      child: ListTile(
        onTap: onTap,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 5),
        leading: Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            color: primaryBlue.withValues(alpha: 0.15),
            borderRadius: BorderRadius.circular(11),
          ),
          child: Icon(icon, color: primaryBlue, size: 22),
        ),
        title: Text(
          title,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 14,
            fontWeight: FontWeight.w600,
          ),
        ),
        trailing: const Icon(Icons.chevron_right_rounded, color: Colors.white54),
      ),
    );
  }
}

class ChannelTile extends StatelessWidget {
  final String name;
  final String image;
  final bool selected;
  final VoidCallback onTap;

  const ChannelTile({
    super.key,
    required this.name,
    this.image = '',
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 9),
      decoration: BoxDecoration(
        color: selected ? primaryBlue.withValues(alpha: 0.18) : cardColor,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: selected ? primaryBlue : borderColor),
      ),
      child: ListTile(
        onTap: onTap,
        contentPadding: const EdgeInsets.symmetric(horizontal: 13, vertical: 3),
        leading: Container(
          width: 43,
          height: 43,
          decoration: BoxDecoration(
            color: const Color(0xFF1A2942),
            borderRadius: BorderRadius.circular(10),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: image.isNotEmpty
                ? Image.network(
                    image,
                    fit: BoxFit.contain,
                    errorBuilder: (_, __, ___) => const Icon(
                      Icons.live_tv_rounded,
                      color: primaryBlue,
                    ),
                  )
                : const Icon(Icons.live_tv_rounded, color: primaryBlue),
          ),
        ),
        title: Text(
          name,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
        ),
        subtitle: Text(
          selected ? 'In riproduzione' : 'Canale TV',
          style: const TextStyle(color: Colors.white38, fontSize: 10),
        ),
        trailing: Icon(
          selected ? Icons.equalizer_rounded : Icons.play_arrow_rounded,
          color: selected ? primaryBlue : Colors.white54,
        ),
      ),
    );
  }
}

class PosterPlaceholder extends StatelessWidget {
  const PosterPlaceholder({super.key});

  @override
  Widget build(BuildContext context) {
    return const Center(
      child: Icon(Icons.movie_outlined, color: primaryBlue, size: 48),
    );
  }
}

class EpisodeTile extends StatelessWidget {
  final String name;
  final VoidCallback onTap;

  const EpisodeTile({super.key, required this.name, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Card(
      color: cardColor,
      child: ListTile(
        onTap: onTap,
        leading: const Icon(Icons.play_circle_outline, color: primaryBlue),
        title: Text(name, style: const TextStyle(color: Colors.white)),
        trailing: const Icon(Icons.chevron_right, color: Colors.white54),
      ),
    );
  }
}

class EmptySection extends StatelessWidget {
  final IconData icon;
  final String title;
  final String description;

  const EmptySection({
    super.key,
    required this.icon,
    required this.title,
    required this.description,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(30),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 65, color: primaryBlue),
            const SizedBox(height: 20),
            Text(
              title,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 22,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              description,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white54, fontSize: 14),
            ),
          ],
        ),
      ),
    );
  }
}

class ErrorView extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;

  const ErrorView({
    super.key,
    required this.message,
    required this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.cloud_off_rounded, color: Colors.redAccent, size: 52),
            const SizedBox(height: 18),
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white70),
            ),
            const SizedBox(height: 22),
            PrimaryButton(text: 'Riprova', onPressed: onRetry),
          ],
        ),
      ),
    );
  }
}

// ============================================================
// LOGO
// ============================================================

class GSCloudLogo extends StatelessWidget {
  const GSCloudLogo({super.key});

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 43,
              height: 43,
              decoration: BoxDecoration(
                color: primaryBlue,
                borderRadius: BorderRadius.circular(13),
                boxShadow: [
                  BoxShadow(
                    color: primaryBlue.withValues(alpha: 0.35),
                    blurRadius: 18,
                    spreadRadius: 1,
                  ),
                ],
              ),
              child: const Icon(
                Icons.play_arrow_rounded,
                color: Colors.white,
                size: 31,
              ),
            ),
            const SizedBox(width: 11),
            const Text(
              'GSCloud',
              style: TextStyle(
                color: Colors.white,
                fontSize: 34,
                fontWeight: FontWeight.bold,
                letterSpacing: -1,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        const Text(
          'ENTERTAINMENT, WITHOUT LIMITS',
          style: TextStyle(
            color: Color(0xFF8FA6CB),
            fontSize: 10,
            fontWeight: FontWeight.w600,
            letterSpacing: 2.1,
          ),
        ),
      ],
    );
  }
}

class GSCloudLogoSmall extends StatelessWidget {
  const GSCloudLogoSmall({super.key});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 32,
          height: 32,
          decoration: BoxDecoration(
            color: primaryBlue,
            borderRadius: BorderRadius.circular(9),
          ),
          child: const Icon(
            Icons.play_arrow_rounded,
            color: Colors.white,
            size: 24,
          ),
        ),
        const SizedBox(width: 9),
        const Text(
          'GSCloud',
          style: TextStyle(
            color: Colors.white,
            fontSize: 23,
            fontWeight: FontWeight.bold,
            letterSpacing: -0.5,
          ),
        ),
      ],
    );
  }
}

// ============================================================
// PULSANTE E CAMPI
// ============================================================

class PrimaryButton extends StatelessWidget {
  final String text;
  final VoidCallback onPressed;

  const PrimaryButton({
    super.key,
    required this.text,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      height: 54,
      child: ElevatedButton(
        onPressed: onPressed,
        style: ElevatedButton.styleFrom(
          backgroundColor: primaryBlue,
          foregroundColor: Colors.white,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(13),
          ),
        ),
        child: Text(
          text,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
        ),
      ),
    );
  }
}

InputDecoration inputDecoration({required String hint}) {
  return InputDecoration(
    hintText: hint,
    hintStyle: const TextStyle(color: Color(0xFF71829E), fontSize: 14),
    filled: true,
    fillColor: cardColor,
    contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 18),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(13),
      borderSide: const BorderSide(color: borderColor, width: 1),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(13),
      borderSide: const BorderSide(color: primaryBlue, width: 1.5),
    ),
  );
}

void showMessage(BuildContext context, String message) {
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text(message)),
  );
}

