import 'dart:io';
import 'dart:math';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:local_auth/local_auth.dart';
import 'package:path_provider/path_provider.dart';
import 'package:video_player/video_player.dart';

const _storage = FlutterSecureStorage();
const _hashKey = 'vault_secret_hash';
const _modeKey = 'vault_lock_mode';
const _bioKey = 'vault_biometrics';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const KhaznatyApp());
}

class KhaznatyApp extends StatelessWidget {
  const KhaznatyApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    title: 'خزنتي',
    theme: ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF6956D9), brightness: Brightness.dark),
      scaffoldBackgroundColor: const Color(0xFF11111A),
      appBarTheme: const AppBarTheme(backgroundColor: Color(0xFF11111A), centerTitle: true),
      inputDecorationTheme: InputDecorationTheme(
        filled: true, fillColor: const Color(0xFF222231),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
      ),
    ),
    home: const GatePage(),
  );
}

String _digest(String value) => sha256.convert(utf8.encode(value)).toString();

class GatePage extends StatefulWidget {
  const GatePage({super.key});
  @override
  State<GatePage> createState() => _GatePageState();
}

class _GatePageState extends State<GatePage> {
  bool _loading = true;
  bool _setup = false;
  String _mode = 'pin';
  String _error = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final hash = await _storage.read(key: _hashKey);
    final mode = await _storage.read(key: _modeKey);
    if (!mounted) return;
    setState(() { _setup = hash == null; _mode = mode ?? 'pin'; _loading = false; });
  }

  Future<void> _success() async {
    if (!mounted) return;
    Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => const VaultPage()));
  }

  Future<void> _saveLock(String value, String mode) async {
    await _storage.write(key: _hashKey, value: _digest(value));
    await _storage.write(key: _modeKey, value: mode);
    await _storage.write(key: _bioKey, value: 'false');
    await _success();
  }

  Future<void> _check(String value) async {
    final saved = await _storage.read(key: _hashKey);
    if (saved != null && _digest(value) == saved) {
      await _success();
    } else if (mounted) {
      setState(() => _error = 'الرمز غير صحيح، حاول مرة أخرى');
    }
  }

  Future<void> _biometric() async {
    try {
      final auth = LocalAuthentication();
      final supported = await auth.isDeviceSupported();
      final available = await auth.getAvailableBiometrics();
      if (!supported || available.isEmpty) {
        setState(() => _error = 'لا توجد بصمة أو ميزة تعرف حيوي مفعّلة على الجهاز');
        return;
      }
      final ok = await auth.authenticate(
        localizedReason: 'افتح خزنتك الخاصة',
        options: const AuthenticationOptions(biometricOnly: true, stickyAuth: true),
      );
      if (ok) await _success();
    } on PlatformException {
      if (mounted) setState(() => _error = 'تعذّر تشغيل التحقق الحيوي');
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              const Icon(Icons.shield_moon_rounded, size: 76, color: Color(0xFFAA9CFF)),
              const SizedBox(height: 14),
              const Text('خزنتي', style: TextStyle(fontSize: 30, fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              Text(_setup ? 'أنشئ قفلًا لحماية صورك وفيديوهاتك' : 'أدخل وسيلة الحماية لفتح خزنتك',
                style: const TextStyle(color: Colors.white70), textAlign: TextAlign.center),
              const SizedBox(height: 28),
              if (_setup)
                SetupLock(onSave: _saveLock)
              else ...[
                if (_mode == 'pin')
                  PinEntry(onSubmit: _check, buttonText: 'فتح الخزنة')
                else
                  PatternEntry(onComplete: _check, title: 'ارسم النمط لفتح الخزنة'),
                if (_error.isNotEmpty) Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(_error, style: const TextStyle(color: Colors.redAccent), textAlign: TextAlign.center),
                ),
                const SizedBox(height: 18),
                OutlinedButton.icon(
                  onPressed: _biometric,
                  icon: const Icon(Icons.fingerprint),
                  label: const Text('فتح بالبصمة أو التعرف على الوجه'),
                ),
                const SizedBox(height: 8),
                const Text('يعتمد التحقق الحيوي على الميزة التي يدعمها جهازك.', style: TextStyle(color: Colors.white54, fontSize: 12), textAlign: TextAlign.center),
              ],
            ]),
          ),
        ),
      ),
    );
  }
}

class SetupLock extends StatefulWidget {
  final Future<void> Function(String, String) onSave;
  const SetupLock({super.key, required this.onSave});
  @override
  State<SetupLock> createState() => _SetupLockState();
}

class _SetupLockState extends State<SetupLock> {
  String _mode = 'pin';
  String _first = '';
  bool _confirm = false;
  String _error = '';

  void _capture(String value) async {
    if (!_confirm) {
      setState(() { _first = value; _confirm = true; _error = 'أعد إدخال نفس ${_mode == 'pin' ? 'الرقم' : 'النمط'} للتأكيد'; });
    } else if (value == _first) {
      await widget.onSave(value, _mode);
    } else {
      setState(() { _first = ''; _confirm = false; _error = 'غير متطابق، ابدأ من جديد'; });
    }
  }

  @override
  Widget build(BuildContext context) => Column(children: [
    SegmentedButton<String>(
      segments: const [
        ButtonSegment(value: 'pin', label: Text('٦ أرقام'), icon: Icon(Icons.dialpad)),
        ButtonSegment(value: 'pattern', label: Text('نمط'), icon: Icon(Icons.gesture)),
      ],
      selected: {_mode},
      onSelectionChanged: (v) => setState(() { _mode = v.first; _first = ''; _confirm = false; _error = ''; }),
    ),
    const SizedBox(height: 20),
    Text(_confirm ? 'التأكيد' : 'إنشاء ${_mode == 'pin' ? 'رمز من ٦ أرقام' : 'نمط من ٤ نقاط على الأقل'}'),
    const SizedBox(height: 12),
    if (_mode == 'pin')
      PinEntry(onSubmit: (v) async {
        if (v.length != 6) { setState(() => _error = 'يجب أن يتكون الرمز من ٦ أرقام'); return; }
        _capture(v);
      }, buttonText: _confirm ? 'تأكيد الرمز' : 'حفظ الرمز')
    else
      PatternEntry(onComplete: (v) async {
        if (v.length < 4) { setState(() => _error = 'ارسم نمطًا يحتوي على ٤ نقاط على الأقل'); return; }
        _capture(v);
      }, title: _confirm ? 'أعد رسم النمط' : 'ارسم النمط'),
    if (_error.isNotEmpty) Padding(padding: const EdgeInsets.all(10), child: Text(_error, style: const TextStyle(color: Colors.orangeAccent))),
  ]);
}

class PinEntry extends StatefulWidget {
  final Future<void> Function(String) onSubmit;
  final String buttonText;
  const PinEntry({super.key, required this.onSubmit, required this.buttonText});
  @override
  State<PinEntry> createState() => _PinEntryState();
}
class _PinEntryState extends State<PinEntry> {
  final _controller = TextEditingController();
  @override
  void dispose() { _controller.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext context) => Column(children: [
    SizedBox(width: 230, child: TextField(
      controller: _controller, textAlign: TextAlign.center, obscureText: true, keyboardType: TextInputType.number,
      maxLength: 6, inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(6)],
      decoration: const InputDecoration(hintText: '••••••', counterText: ''),
    )),
    const SizedBox(height: 12),
    FilledButton(onPressed: () => widget.onSubmit(_controller.text), child: Text(widget.buttonText)),
  ]);
}

class PatternEntry extends StatefulWidget {
  final Future<void> Function(String) onComplete;
  final String title;
  const PatternEntry({super.key, required this.onComplete, required this.title});
  @override
  State<PatternEntry> createState() => _PatternEntryState();
}
class _PatternEntryState extends State<PatternEntry> {
  final List<int> _points = [];
  int? _hit(Offset p, Size size) {
    final cellW = size.width / 3, cellH = size.height / 3;
    for (int i = 0; i < 9; i++) {
      final center = Offset((i % 3 + .5) * cellW, (i ~/ 3 + .5) * cellH);
      if ((p - center).distance < min(cellW, cellH) * .38) return i;
    }
    return null;
  }
  void _add(Offset p, Size size) {
    final n = _hit(p, size);
    if (n != null && !_points.contains(n)) setState(() => _points.add(n));
  }
  @override
  Widget build(BuildContext context) => Column(children: [
    Text(widget.title),
    const SizedBox(height: 8),
    SizedBox(width: 260, height: 260, child: LayoutBuilder(builder: (context, c) =>
      GestureDetector(
        onPanStart: (d) => _add(d.localPosition, c.biggest),
        onPanUpdate: (d) => _add(d.localPosition, c.biggest),
        onPanEnd: (_) { if (_points.isNotEmpty) widget.onComplete(_points.join('-')); },
        child: CustomPaint(painter: _PatternPainter(_points), child: const SizedBox.expand()),
      ))),
    TextButton(onPressed: () => setState(_points.clear), child: const Text('مسح النمط')),
  ]);
}
class _PatternPainter extends CustomPainter {
  final List<int> points;
  _PatternPainter(this.points);
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..color = const Color(0xFFAA9CFF)..strokeWidth = 5..strokeCap = StrokeCap.round;
    final centers = List.generate(9, (i) => Offset((i % 3 + .5) * size.width / 3, (i ~/ 3 + .5) * size.height / 3));
    for (int i = 1; i < points.length; i++) canvas.drawLine(centers[points[i-1]], centers[points[i]], p);
    for (int i = 0; i < 9; i++) {
      final selected = points.contains(i);
      canvas.drawCircle(centers[i], selected ? 13 : 9, Paint()..color = selected ? const Color(0xFFAA9CFF) : Colors.white54);
    }
  }
  @override
  bool shouldRepaint(covariant _PatternPainter old) => old.points != points;
}

class VaultPage extends StatefulWidget {
  const VaultPage({super.key});
  @override
  State<VaultPage> createState() => _VaultPageState();
}
class _VaultPageState extends State<VaultPage> {
  List<File> _files = [];
  bool _busy = false;
  String _message = '';
  @override
  void initState() { super.initState(); _refresh(); }
  Future<Directory> _vaultDir() async {
    final base = await getApplicationSupportDirectory();
    final dir = Directory('${base.path}/private_vault');
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }
  Future<void> _refresh() async {
    final dir = await _vaultDir();
    final list = dir.listSync().whereType<File>().where((f) => !f.path.endsWith('.nomedia')).toList();
    list.sort((a,b) => b.lastModifiedSync().compareTo(a.lastModifiedSync()));
    if (mounted) setState(() => _files = list);
  }
  Future<void> _import() async {
    setState(() { _busy = true; _message = ''; });
    try {
      final result = await FilePicker.platform.pickFiles(type: FileType.media, allowMultiple: true);
      if (result != null) {
        final dir = await _vaultDir();
        for (final item in result.files) {
          final path = item.path;
          if (path == null) continue;
          final ext = item.extension ?? 'bin';
          final safeName = '${DateTime.now().microsecondsSinceEpoch}_${Random().nextInt(99999)}.$ext';
          await File(path).copy('${dir.path}/$safeName');
        }
        await File('${dir.path}/.nomedia').writeAsString('');
        await _refresh();
        if (mounted) setState(() => _message = 'تم حفظ الملفات داخل الخزنة الخاصة');
      }
    } catch (_) {
      if (mounted) setState(() => _message = 'تعذّر استيراد الملفات. تحقق من مساحة الجهاز والصلاحيات.');
    } finally { if (mounted) setState(() => _busy = false); }
  }
  Future<void> _delete(File file) async {
    final yes = await showDialog<bool>(context: context, builder: (c) => AlertDialog(
      title: const Text('حذف الملف؟'), content: const Text('سيتم حذف النسخة الموجودة داخل الخزنة.'),
      actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('إلغاء')), FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('حذف'))],
    ));
    if (yes == true) { await file.delete(); await _refresh(); }
  }
  bool _isVideo(File f) => ['mp4','mov','mkv','webm','3gp'].contains(f.path.split('.').last.toLowerCase());
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('خزنتي'), actions: [
      IconButton(tooltip: 'قفل الخزنة', onPressed: () => Navigator.of(context).pushAndRemoveUntil(MaterialPageRoute(builder: (_) => const GatePage()), (_) => false), icon: const Icon(Icons.lock_outline)),
    ]),
    floatingActionButton: FloatingActionButton.extended(onPressed: _busy ? null : _import, icon: const Icon(Icons.add), label: const Text('إضافة صور وفيديوهات')),
    body: Column(children: [
      Container(margin: const EdgeInsets.all(16), padding: const EdgeInsets.all(16), decoration: BoxDecoration(color: const Color(0xFF242238), borderRadius: BorderRadius.circular(18)),
        child: Row(children: [const Icon(Icons.lock, color: Color(0xFFAA9CFF), size: 30), const SizedBox(width: 12), Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('ملفاتك في مساحة خاصة', style: TextStyle(fontWeight: FontWeight.bold)),
          Text('${_files.length} ملف محفوظ — لا يظهر في معرض الصور', style: const TextStyle(color: Colors.white70, fontSize: 12)),
        ]))])),
      if (_busy) const LinearProgressIndicator(),
      if (_message.isNotEmpty) Padding(padding: const EdgeInsets.all(8), child: Text(_message, style: const TextStyle(color: Colors.greenAccent))),
      Expanded(child: _files.isEmpty
        ? const Center(child: Column(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.photo_library_outlined, size: 58, color: Colors.white38), SizedBox(height: 12), Text('الخزنة فارغة'), Text('اضغط «إضافة صور وفيديوهات» للبدء', style: TextStyle(color: Colors.white54))]))
        : GridView.builder(padding: const EdgeInsets.fromLTRB(12, 4, 12, 90), gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 3, crossAxisSpacing: 8, mainAxisSpacing: 8), itemCount: _files.length, itemBuilder: (context, i) {
          final f = _files[i], video = _isVideo(_files[i]);
          return GestureDetector(
            onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => ViewerPage(file: f, video: video))),
            onLongPress: () => _delete(f),
            child: ClipRRect(borderRadius: BorderRadius.circular(12), child: Container(color: const Color(0xFF29293A), child: Stack(fit: StackFit.expand, children: [
              if (!video) Image.file(f, fit: BoxFit.cover, errorBuilder: (_,__,___) => const Icon(Icons.broken_image))
              else const Center(child: Icon(Icons.play_circle_fill, size: 48, color: Colors.white)),
              if (video) const Positioned(bottom: 6, right: 6, child: Icon(Icons.videocam, size: 18)),
            ]))),
          );
        })),
    ]),
  );
}

class ViewerPage extends StatefulWidget {
  final File file;
  final bool video;
  const ViewerPage({super.key, required this.file, required this.video});
  @override
  State<ViewerPage> createState() => _ViewerPageState();
}
class _ViewerPageState extends State<ViewerPage> {
  VideoPlayerController? _controller;
  String? _error;
  @override
  void initState() {
    super.initState();
    if (widget.video) {
      _controller = VideoPlayerController.file(widget.file)..initialize().then((_) {
        if (mounted) setState(() {});
      }).catchError((_) { if (mounted) setState(() => _error = 'تعذّر تشغيل هذا الفيديو'); });
    }
  }
  @override
  void dispose() { _controller?.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.video ? 'مشاهدة الفيديو' : 'عرض الصورة')),
    body: Center(child: _error != null ? Text(_error!) : widget.video
      ? (_controller?.value.isInitialized == true
        ? AspectRatio(aspectRatio: _controller!.value.aspectRatio, child: Stack(alignment: Alignment.bottomCenter, children: [
            VideoPlayer(_controller!),
            IconButton.filled(onPressed: () => setState(() => _controller!.value.isPlaying ? _controller!.pause() : _controller!.play()), icon: Icon(_controller!.value.isPlaying ? Icons.pause : Icons.play_arrow)),
          ]))
        : const CircularProgressIndicator())
      : InteractiveViewer(child: Image.file(widget.file, fit: BoxFit.contain))),
  );
}
