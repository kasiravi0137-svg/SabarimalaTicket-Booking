import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

const kStartUrl = 'https://sabarimalaonline.org/#/login';

// Builds a one second beep-beep WAV in memory, so no sound file is needed.
Uint8List buildBeep() {
  const rate = 22050;
  final d = ByteData(44 + rate * 2);
  void text(int at, String s) {
    for (var i = 0; i < s.length; i++) {
      d.setUint8(at + i, s.codeUnitAt(i));
    }
  }

  text(0, 'RIFF');
  d.setUint32(4, 36 + rate * 2, Endian.little);
  text(8, 'WAVEfmt ');
  d.setUint32(16, 16, Endian.little);
  d.setUint16(20, 1, Endian.little);
  d.setUint16(22, 1, Endian.little);
  d.setUint32(24, rate, Endian.little);
  d.setUint32(28, rate * 2, Endian.little);
  d.setUint16(32, 2, Endian.little);
  d.setUint16(34, 16, Endian.little);
  text(36, 'data');
  d.setUint32(40, rate * 2, Endian.little);
  for (var i = 0; i < rate; i++) {
    final on = (i * 4 ~/ rate).isEven;
    final v = on ? (sin(2 * pi * 1500 * i / rate) * 30000).round() : 0;
    d.setInt16(44 + i * 2, v, Endian.little);
  }
  return d.buffer.asUint8List();
}

// The foreground service only keeps the app alive; checking stays in the page.
@pragma('vm:entry-point')
void startCallback() {
  FlutterForegroundTask.setTaskHandler(KeepAliveHandler());
}

class KeepAliveHandler extends TaskHandler {
  @override
  Future<void> onStart(DateTime timestamp, TaskStarter starter) async {}

  @override
  void onRepeatEvent(DateTime timestamp) {}

  @override
  Future<void> onDestroy(DateTime timestamp, bool isTimeout) async {}
}

// The app works up to and including 19 January 2027.
final kExpiry = DateTime(2027, 1, 20);

bool isExpired() => !DateTime.now().isBefore(kExpiry);

class ExpiredPage extends StatelessWidget {
  const ExpiredPage({super.key});

  @override
  Widget build(BuildContext context) => const PopScope(
        canPop: false,
        child: Scaffold(
          body: Center(
            child: Text(
              'App was expired',
              style: TextStyle(fontSize: 26, fontWeight: FontWeight.bold),
            ),
          ),
        ),
      );
}

void main() => runApp(const AlertApp());

class AlertApp extends StatelessWidget {
  const AlertApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Sabarimala Alert',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          colorSchemeSeed: const Color(0xFFCC8400),
          useMaterial3: true,
        ),
        home: isExpired() ? const ExpiredPage() : const SetupPage(),
      );
}

const kMonths = {'DEC': 'December', 'JAN': 'January', 'FEB': 'February'};

const kRoutes = {
  'Erumely (46 Kms)': 'Erumely - Kalaketti Traditional Path - 46 Kms',
  'Vandiperiyar (16 Kms)': 'Vandiperiyar - Sathram - Pulmedu - 16 Kms',
  'Pamba (4 Kms)': 'Pamba - Marakkoottam - 4 Kms',
};

const kRelations = [
  'Father', 'Mother', 'Brother', 'Sister', 'Son', 'Daughter',
  'Husband', 'Wife', 'Friend', 'Other',
];

const kColors = {
  'green': 'Green',
  'other': 'Other colour',
  'red': 'Red (for testing)',
};

class SetupPage extends StatefulWidget {
  const SetupPage({super.key});

  @override
  State<SetupPage> createState() => _SetupPageState();
}

class _SetupPageState extends State<SetupPage> {
  final _store = const FlutterSecureStorage();
  final _user = TextEditingController();
  final _pass = TextEditingController();
  final Set<String> _months = {'DEC', 'JAN'};
  bool _hide = true;
  bool _loaded = false;
  bool _editing = true;
  final Set<String> _colors = {'green', 'other'};
  bool _nomOn = false;
  final _nomName = TextEditingController();
  final _nomAge = TextEditingController();
  String _nomRel = 'Brother';
  bool _slotOn = true;
  String _route = 'Erumely (46 Kms)';
  bool _useCount = false;
  int _minCount = 5;
  DateTime? _from;
  DateTime? _to;
  final List<String> _names = [];
  final _nameCtl = TextEditingController();
  bool _wish = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final u = await _store.read(key: 'user');
    final p = await _store.read(key: 'pass');
    final m = await _store.read(key: 'months');
    final c = await _store.read(key: 'colors');
    final nOn = await _store.read(key: 'nom_on');
    final nName = await _store.read(key: 'nom_name');
    final nAge = await _store.read(key: 'nom_age');
    final nRel = await _store.read(key: 'nom_rel');
    final sOn = await _store.read(key: 'slot_on');
    final sRoute = await _store.read(key: 'slot_route');
    final sCount = await _store.read(key: 'slot_count');
    final sMin = await _store.read(key: 'slot_min');
    final rFrom = await _store.read(key: 'rng_from');
    final rTo = await _store.read(key: 'rng_to');
    final namesJson = await _store.read(key: 'names');
    final wishV = await _store.read(key: 'wish');
    if (!mounted) return;
    setState(() {
      _user.text = u ?? '';
      _pass.text = p ?? '';
      _editing = _user.text.isEmpty || _pass.text.isEmpty;
      _loaded = true;
      _nomOn = nOn == '1';
      _nomName.text = nName ?? '';
      _nomAge.text = nAge ?? '';
      if (nRel != null && kRelations.contains(nRel)) _nomRel = nRel;
      if (sOn != null) _slotOn = sOn == '1';
      if (sRoute != null && kRoutes.containsKey(sRoute)) _route = sRoute;
      _useCount = sCount == '1';
      _minCount = int.tryParse(sMin ?? '') ?? 5;
      _from = DateTime.tryParse(rFrom ?? '');
      _to = DateTime.tryParse(rTo ?? '');
      _wish = wishV != '0';
      try {
        _names
          ..clear()
          ..addAll((jsonDecode(namesJson ?? '[]') as List).cast<String>());
      } catch (_) {}
      if (c != null && c.isNotEmpty) {
        _colors
          ..clear()
          ..addAll(c.split(',').where(kColors.containsKey));
      }
      if (m != null && m.isNotEmpty) {
        _months
          ..clear()
          ..addAll(m.split(',').where(kMonths.containsKey));
      }
    });
  }

  @override
  void dispose() {
    _user.dispose();
    _pass.dispose();
    _nomName.dispose();
    _nomAge.dispose();
    super.dispose();
  }

  Future<void> _go() async {
    if (isExpired()) {
      Navigator.pushAndRemoveUntil(context,
          MaterialPageRoute(builder: (_) => const ExpiredPage()), (_) => false);
      return;
    }
    if (_user.text.trim().isEmpty || _pass.text.isEmpty ||
        _months.isEmpty ||
        _colors.isEmpty ||
        (_nomOn &&
            (_nomName.text.trim().isEmpty || _nomAge.text.trim().isEmpty))) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Enter username, password, month, colour and nominee details')));
      return;
    }
    await _store.write(key: 'user', value: _user.text.trim());
    await _store.write(key: 'pass', value: _pass.text);
    await _store.write(key: 'months', value: _months.join(','));
    await _store.write(key: 'colors', value: _colors.join(','));
    await _store.write(key: 'nom_on', value: _nomOn ? '1' : '0');
    await _store.write(key: 'nom_name', value: _nomName.text.trim());
    await _store.write(key: 'nom_age', value: _nomAge.text.trim());
    await _store.write(key: 'nom_rel', value: _nomRel);
    await _store.write(key: 'slot_on', value: _slotOn ? '1' : '0');
    await _store.write(key: 'slot_route', value: _route);
    await _store.write(key: 'slot_count', value: _useCount ? '1' : '0');
    await _store.write(key: 'slot_min', value: _minCount.toString());
    await _store.write(key: 'rng_from', value: _from?.toIso8601String() ?? '');
    await _store.write(key: 'rng_to', value: _to?.toIso8601String() ?? '');
    await _store.write(key: 'names', value: jsonEncode(_names));
    await _store.write(key: 'wish', value: _wish ? '1' : '0');
    if (!mounted) return;
    setState(() => _editing = false);
    Navigator.push(
      context,
      MaterialPageRoute(
          builder: (_) =>
              HomePage(
              months: _months.toList(),
              colors: _colors.toList(),
              nominee: _nomOn
                  ? {
                      'name': _nomName.text.trim(),
                      'age': _nomAge.text.trim(),
                      'rel': _nomRel,
                    }
                  : null,
              booking: <String, dynamic>{'names': _names.toList(), 'wish': _wish},
              slot: _slotOn
                  ? <String, dynamic>{
                      'route': kRoutes[_route]!,
                      'useCount': _useCount,
                      'min': _minCount,
                      'max': 5,
                      'from': _key(_from),
                      'to': _key(_to),
                    }
                  : null)),
    );
  }

  void _addName() {
    final v = _nameCtl.text.trim();
    if (v.isEmpty) return;
    if (_names.length >= 5) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Maximum 5 pilgrims')));
      return;
    }
    setState(() {
      _names.add(v);
      _nameCtl.clear();
    });
  }

  // Date as (year*12+month)*100+day, the same number the page script uses.
  int? _key(DateTime? d) => d == null ? null : (d.year * 12 + d.month - 1) * 100 + d.day;

  String _fmt(DateTime? d) => d == null
      ? 'Any'
      : '${d.day.toString().padLeft(2, '0')}-${d.month.toString().padLeft(2, '0')}-${d.year}';

  Future<void> _pickDate(bool isFrom) async {
    final now = DateTime.now();
    final init = (isFrom ? _from : _to) ?? now;
    final d = await showDatePicker(
      context: context,
      initialDate: init.isBefore(now) ? now : init,
      firstDate: now,
      lastDate: DateTime(now.year + 2),
    );
    if (d == null || !mounted) return;
    setState(() {
      if (isFrom) {
        _from = d;
        if (_to != null && _to!.isBefore(d)) _to = d;
      } else {
        _to = d;
        if (_from != null && _from!.isAfter(d)) _from = d;
      }
    });
  }

  String _rangeText() => (_from == null && _to == null)
      ? 'All green dates'
      : '${_fmt(_from)} to ${_fmt(_to)}';

  Widget _row(IconData icon, String label, String value) => Card(
        child: ListTile(
          leading: Icon(icon),
          title: Text(label),
          subtitle: Text(value, style: const TextStyle(fontSize: 18)),
        ),
      );

  // Read-only view of the saved details.
  List<Widget> _summary() => [
        _row(Icons.person, 'Username', _user.text),
        _row(Icons.lock, 'Password', '••••••••'),
        _row(Icons.calendar_month, 'Months',
            kMonths.keys.where(_months.contains).map((k) => kMonths[k]).join(', ')),
        _row(Icons.palette, 'Alarm on colour',
            kColors.keys.where(_colors.contains).map((k) => kColors[k]).join(', ')),
        _row(Icons.access_time, 'Slot check',
            _slotOn
                ? '$_route, ${_useCount ? 'at least $_minCount' : 'any green slot'}'
                : 'Off'),
        _row(Icons.group, 'Pilgrims',
            _names.isEmpty ? 'None added' : _names.join(', ')),
        _row(Icons.playlist_add_check, 'Auto Add to Wishlist', _wish ? 'On' : 'Off'),
        _row(Icons.date_range, 'Check dates',
            _slotOn ? _rangeText() : 'Off'),
        _row(Icons.family_restroom, 'Nominee',
            _nomOn ? '${_nomName.text}, ${_nomAge.text}, $_nomRel' : 'Not used'),
        const SizedBox(height: 24),
        FilledButton(onPressed: _go, child: const Text('Start')),
        const SizedBox(height: 8),
        OutlinedButton(
          onPressed: () => setState(() => _editing = true),
          child: const Text('Edit details'),
        ),
      ];

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Ayyappa Alert')),
        body: !_loaded
            ? const Center(child: CircularProgressIndicator())
            : ListView(
          padding: const EdgeInsets.all(20),
          children: !_editing ? _summary() : [
            TextField(
              controller: _user,
              decoration: const InputDecoration(
                  labelText: 'Username', border: OutlineInputBorder()),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _pass,
              obscureText: _hide,
              decoration: InputDecoration(
                labelText: 'Password',
                border: const OutlineInputBorder(),
                suffixIcon: IconButton(
                  icon: Icon(_hide ? Icons.visibility : Icons.visibility_off),
                  onPressed: () => setState(() => _hide = !_hide),
                ),
              ),
            ),
            const SizedBox(height: 20),
            const Text('Select months'),
            Wrap(
              spacing: 8,
              children: [
                for (final e in kMonths.entries)
                  FilterChip(
                    label: Text(e.value),
                    selected: _months.contains(e.key),
                    onSelected: (on) => setState(
                        () => on ? _months.add(e.key) : _months.remove(e.key)),
                  ),
              ],
            ),
            const SizedBox(height: 20),
            const Text('Alarm on colour'),
            Wrap(
              spacing: 8,
              children: [
                for (final e in kColors.entries)
                  FilterChip(
                    label: Text(e.value),
                    selected: _colors.contains(e.key),
                    onSelected: (on) => setState(
                        () => on ? _colors.add(e.key) : _colors.remove(e.key)),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Check slots on green dates'),
              subtitle: const Text('Picks the date and route, then reads slots'),
              value: _slotOn,
              onChanged: (v) => setState(() => _slotOn = v),
            ),
            if (_slotOn) ...[
              const Text('Route'),
              Wrap(
                spacing: 8,
                children: [
                  for (final r in kRoutes.keys)
                    ChoiceChip(
                      label: Text(r),
                      selected: _route == r,
                      onSelected: (_) => setState(() => _route = r),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              const Text('Check only these dates (optional)'),
              Wrap(
                spacing: 8,
                children: [
                  OutlinedButton(
                    onPressed: () => _pickDate(true),
                    child: Text('From: ${_fmt(_from)}'),
                  ),
                  OutlinedButton(
                    onPressed: () => _pickDate(false),
                    child: Text('To: ${_fmt(_to)}'),
                  ),
                  if (_from != null || _to != null)
                    TextButton(
                      onPressed: () => setState(() {
                        _from = null;
                        _to = null;
                      }),
                      child: const Text('Clear'),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              const Text('Ring the alarm when'),
              Wrap(
                spacing: 8,
                children: [
                  ChoiceChip(
                    label: const Text('Any slot is green'),
                    selected: !_useCount,
                    onSelected: (_) => setState(() => _useCount = false),
                  ),
                  ChoiceChip(
                    label: const Text('Availability is at least'),
                    selected: _useCount,
                    onSelected: (_) => setState(() => _useCount = true),
                  ),
                ],
              ),
              if (_useCount)
                Row(
                  children: [
                    IconButton(
                      icon: const Icon(Icons.remove),
                      onPressed: () => setState(
                          () => _minCount = _minCount > 1 ? _minCount - 1 : 1),
                    ),
                    Text('$_minCount', style: const TextStyle(fontSize: 20)),
                    IconButton(
                      icon: const Icon(Icons.add),
                      onPressed: () => setState(() => _minCount++),
                    ),
                  ],
                ),
            ],
            const SizedBox(height: 12),
            const Text('Pilgrim names (max 5)'),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _nameCtl,
                    textCapitalization: TextCapitalization.words,
                    decoration: const InputDecoration(
                        labelText: 'Pilgrim name', border: OutlineInputBorder()),
                    onSubmitted: (_) => _addName(),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(onPressed: _addName, child: const Text('Add')),
              ],
            ),
            for (var i = 0; i < _names.length; i++)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: Text('${i + 1}.'),
                title: Text(_names[i], style: const TextStyle(fontSize: 16)),
                trailing: IconButton(
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () => setState(() => _names.removeAt(i)),
                ),
              ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Auto click Add to Wishlist'),
              subtitle: const Text(
                  'Picks these pilgrims, sets both contributions to No, then adds to wishlist'),
              value: _wish,
              onChanged: (v) => setState(() => _wish = v),
            ),
            const SizedBox(height: 12),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Nominee details'),
              subtitle: const Text('Same details are filled for every pilgrim'),
              value: _nomOn,
              onChanged: (v) => setState(() => _nomOn = v),
            ),
            if (_nomOn) ...[
              TextField(
                controller: _nomName,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(
                    labelText: 'Nominee name', border: OutlineInputBorder()),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _nomAge,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                    labelText: 'Nominee age', border: OutlineInputBorder()),
              ),
              const SizedBox(height: 12),
              const Text('Relationship'),
              Wrap(
                spacing: 8,
                children: [
                  for (final r in kRelations)
                    ChoiceChip(
                      label: Text(r),
                      selected: _nomRel == r,
                      onSelected: (_) => setState(() => _nomRel = r),
                    ),
                ],
              ),
            ],
            const SizedBox(height: 24),
            FilledButton(onPressed: _go, child: const Text('Save and Start')),
          ],
        ),
      );
}

class HomePage extends StatefulWidget {
  const HomePage(
      {super.key,
      required this.months,
      required this.colors,
      this.nominee,
      this.booking,
      this.slot});

  final List<String> months;
  final List<String> colors;
  final Map<String, String>? nominee;
  final Map<String, dynamic>? slot;
  final Map<String, dynamic>? booking;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  late final WebViewController _c;
  final AudioPlayer _player = AudioPlayer();
  final _store = const FlutterSecureStorage();
  String? _qUrl;
  int _loginTries = 0;
  int _fastTries = 0;
  bool _fast = false;
  bool _skipReload = false;
  int _stuckTries = 0;
  final List<String> _log = [];
  bool _monitoring = false;
  bool _alarm = false;
  String _hitText = '';
  String _status =
      'Starting...';
  int _intervalSec = 30;
  int _run = 0;
  int _cycles = 0;
  bool _sampleLogged = false;
  Completer<void>? _pageDone;
  Completer<Map<String, dynamic>>? _report;

  @override
  void initState() {
    super.initState();
    _store.read(key: 'interval').then((v) {
      final n = int.tryParse(v ?? '');
      if (n != null && const [5, 10, 15, 20, 30, 45, 60].contains(n) && mounted) {
        setState(() => _intervalSec = n);
      }
    });
    _pageDone = Completer<void>();
    _c = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..addJavaScriptChannel(
        'Report',
        onMessageReceived: (m) {
          try {
            final d = jsonDecode(m.message) as Map<String, dynamic>;
            if (d['state'] == 'book') {
              final b = _bookDone;
              if (b != null && !b.isCompleted) b.complete(d);
              return;
            }
            final r = _report;
            if (r != null && !r.isCompleted) r.complete(d);
          } catch (e) {
            _addLog('bad report: $e');
          }
        },
      )
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageFinished: (url) {
            final p = _pageDone;
            if (p != null && !p.isCompleted) p.complete();
          },
          onWebResourceError: (e) => _addLog('web error: ${e.description}'),
        ),
      )
      ..loadRequest(Uri.parse(kStartUrl));
    // Lets the website's "choose file" buttons open the phone's file picker.
    final platform = _c.platform;
    if (platform is AndroidWebViewController) {
      platform.setOnShowFileSelector(_pickFile);
    }
    _autoStart();
    // Fills the nominee table (and sets the clean-project option to No)
    // whenever the booking page shows them.
    _fillTimer = Timer.periodic(const Duration(seconds: 3), (_) {
      _dismissPopup();
      _autofill();
    });
  }

  Future<List<String>> _pickFile(FileSelectorParams params) async {
    try {
      final res = await FilePicker.platform.pickFiles(
        allowMultiple: params.mode == FileSelectorMode.openMultiple,
      );
      if (res == null) return [];
      _addLog('file chosen');
      return res.files
          .where((f) => f.path != null)
          .map((f) => Uri.file(f.path!).toString())
          .toList();
    } catch (e) {
      _addLog('file picker error: $e');
      return [];
    }
  }

  Timer? _fillTimer;
  String _lastFill = '';
  Completer<Map<String, dynamic>>? _bookDone;
  bool _booking = false;

  // After an alarm: picks the saved pilgrims, sets both contributions to No
  // and taps Add to Wishlist. It never books or pays.
  Future<void> _runBooking() async {
    final b = widget.booking;
    if (b == null || b['wish'] != true || _booking) return;
    _booking = true;
    try {
      _bookDone = Completer<Map<String, dynamic>>();
      await Future.delayed(const Duration(seconds: 1));
      _addLog('booking: filling pilgrims');
      final sl = widget.slot;
      final need = (sl != null && sl['useCount'] == true) ? (sl['min'] as int) : 1;
      await _c.runJavaScript('${_bookJs}(${jsonEncode(b['names'])}, $need);');
      final r = await _bookDone!.future.timeout(const Duration(seconds: 45));
      _addLog('booking: ${r['msg']}');
      if (r['ok'] == true) {
        _notify('Added to Wishlist', 'Open the app and finish booking now');
      }
    } catch (e) {
      _addLog('booking error: $e');
    } finally {
      _booking = false;
    }
  }

  // Closes the "Important" announcement popup (clicks "Click-Here").
  Future<void> _dismissPopup() async {
    if (!mounted || _booking) return;
    try {
      final r = await _c.runJavaScriptReturningResult(r'''
(function(){
  var vis = function(e){ var r = e.getBoundingClientRect(); return r.width > 8 && r.height > 8; };
  var modal = document.querySelector('.modal.show, .modal-dialog, [role=dialog], .swal2-popup, .mat-dialog-container, .cdk-overlay-pane');
  if (!modal || !vis(modal)) return 'none';
  var btns = Array.from(modal.querySelectorAll('button, a, input[type=button]')).filter(vis);
  var b = btns.find(function(e){ return /click.?here/i.test(e.textContent || e.value || ''); })
       || btns.find(function(e){ return /close|ok|dismiss|×/i.test(e.textContent || e.value || e.getAttribute('aria-label') || ''); });
  if (!b) return 'nobutton';
  b.click();
  return 'clicked';
})();
''');
      final t = r.toString().replaceAll('"', '');
      if (t == 'clicked') _addLog('popup closed (Click-Here)');
    } catch (_) {}
  }

  Future<void> _autofill() async {
    if (!mounted || _booking) return;
    final n = widget.nominee;
    try {
      final res = await _c.runJavaScriptReturningResult(
          '${_fillJs}(${jsonEncode(n?['name'] ?? '')}, ${jsonEncode(n?['age'] ?? '')}, ${jsonEncode(n?['rel'] ?? '')});');
      final r = res.toString().replaceAll('"', '');
      if (r != _lastFill && r.isNotEmpty && r != 'none') {
        _lastFill = r;
        _addLog('autofill: $r');
      } else if (r == 'none') {
        _lastFill = '';
      }
    } catch (_) {}
  }

  Future<void> _autoStart() async {
    await _loadLog();
    try {
      await _pageDone!.future.timeout(const Duration(seconds: 30));
    } catch (_) {
      _addLog('first load slow');
    }
    await Future.delayed(const Duration(seconds: 2));
    if (mounted) await _start();
  }

  Future<void> _sound({required bool loop}) async {
    try {
      await _player.stop();
      await _player.setAudioContext(AudioContext(
        android: const AudioContextAndroid(
          usageType: AndroidUsageType.alarm,
          contentType: AndroidContentType.sonification,
          audioFocus: AndroidAudioFocus.gainTransient,
        ),
      ));
      await _player.setReleaseMode(loop ? ReleaseMode.loop : ReleaseMode.stop);
      await _player.play(
        BytesSource(buildBeep(), mimeType: 'audio/wav'),
        volume: 1.0,
      );
    } catch (e) {
      _addLog('sound error: $e');
    }
  }

  @override
  void dispose() {
    _fillTimer?.cancel();
    _monitoring = false;
    _log.add(_line('screen closed'));
    _saveLog();
    _player.dispose();
    FlutterForegroundTask.stopService();
    WakelockPlus.disable();
    super.dispose();
  }

  bool _logLoaded = false;
  Future<void> _saving = Future<void>.value();

  String _line(String s) {
    final n = DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(n.day)}/${two(n.month)} ${two(n.hour)}:${two(n.minute)}:${two(n.second)} $s';
  }

  void _addLog(String s) {
    _log.add(_line(s));
    if (_log.length > 1000) _log.removeAt(0);
    _saveLog();
    if (mounted) setState(() {});
  }

  // Writes run one after another, only after the old log has been read.
  void _saveLog() {
    if (!_logLoaded) return;
    final text = _log.join('\n');
    _saving = _saving
        .then((_) => _store.write(key: 'log', value: text))
        .catchError((_) {});
  }

  Future<void> _loadLog() async {
    try {
      final old = await _store.read(key: 'log');
      if (old != null && old.isNotEmpty) _log.insertAll(0, old.split('\n'));
    } catch (_) {}
    _logLoaded = true;
    _addLog('screen opened');
  }

  Future<void> _editLogin() async {
    final user = TextEditingController(text: await _store.read(key: 'user'));
    final pass = TextEditingController();
    if (!mounted) return;
    final action = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Auto login'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: user,
              decoration: const InputDecoration(labelText: 'Username'),
            ),
            TextField(
              controller: pass,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'Password'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, 'delete'),
            child: const Text('Delete'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, 'save'),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (action == 'save' && user.text.isNotEmpty && pass.text.isNotEmpty) {
      await _store.write(key: 'user', value: user.text.trim());
      await _store.write(key: 'pass', value: pass.text);
      _loginTries = 0;
      _addLog('login saved');
    } else if (action == 'delete') {
      await _store.delete(key: 'user');
      await _store.delete(key: 'pass');
      _addLog('login deleted');
    }
  }

  void _needUser(String msg) {
    _notify('Ayyappa Alert needs you', msg);
    if (mounted) setState(() => _status = msg);
    _addLog(msg);
    _sound(loop: false);
  }

  // Fills the login form. Stops after 2 tries so the account is not locked.
  Future<void> _autoLogin() async {
    final user = await _store.read(key: 'user');
    final pass = await _store.read(key: 'pass');
    if (user == null || pass == null) {
      _needUser('Please log in (save details using the key icon)');
      return;
    }
    if (_loginTries >= 2) {
      _needUser('Auto login failed. Please log in yourself.');
      return;
    }
    _loginTries++;
    try {
      for (var i = 0; i < 10; i++) {
        final has = await _c.runJavaScriptReturningResult(
            "document.querySelector('input[type=password]') ? 1 : 0");
        if (has.toString().contains('1')) break;
        await Future.delayed(const Duration(seconds: 1));
      }
      await _dismissPopup();
      await Future.delayed(const Duration(milliseconds: 800));
      final res = await _c.runJavaScriptReturningResult('''
(function(u, p){
  var pw = document.querySelector('input[type=password]');
  if (!pw) return 'noform';
  var all = Array.from(document.querySelectorAll('input'));
  var us = all.slice(0, all.indexOf(pw)).reverse().find(function(i){
    return ['text','email','tel','number',''].indexOf(i.getAttribute('type') || '') >= 0;
  });
  if (!us) return 'noform';
  var set = Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value').set;
  [[us, u], [pw, p]].forEach(function(x){
    set.call(x[0], x[1]);
    ['input','change','blur'].forEach(function(n){
      x[0].dispatchEvent(new Event(n, {bubbles: true}));
    });
  });
  if (document.querySelector('[id*=captcha i],[class*=captcha i],[placeholder*=captcha i],iframe[src*=captcha i]')) return 'captcha';
  setTimeout(function(){
    var root = pw.closest('form') || document;
    var b = Array.from(root.querySelectorAll('button,input[type=submit]')).find(function(e){
      return e.type === 'submit' || /log ?in|sign ?in/i.test(e.textContent || e.value || '');
    });
    if (b) b.click();
  }, 800);
  return 'sent';
})(${jsonEncode(user)}, ${jsonEncode(pass)});
''');
      if (res.toString().contains('captcha')) {
        _needUser('Type the captcha and tap Login.');
        await Future.delayed(const Duration(seconds: 60));
        return;
      }
      _addLog('login form result: $res');
      if (res.toString().contains('noform')) {
        _needUser('Login form not found. Please log in yourself.');
        return;
      }
      _addLog('auto login try $_loginTries');
      for (var i = 0; i < 12; i++) {
        await Future.delayed(const Duration(seconds: 1));
        final url = await _c.currentUrl() ?? '';
        if (!url.toLowerCase().contains('login')) {
          _addLog('login ok');
          if (mounted) setState(() => _status = 'Logged in');
          await Future.delayed(const Duration(seconds: 1));
          await _goVirtualQ();
          return;
        }
      }
      _addLog('still on login page');
    } catch (e) {
      _addLog('auto login error: $e');
    }
  }

  // Opens the Virtual-Q page: saved address first, otherwise the menu item.
  Future<void> _goVirtualQ() async {
    try {
      final target = _qUrl;
      if (target != null && await _c.currentUrl() != target) {
        _addLog('opening saved Virtual-Q page');
        await _c.loadRequest(Uri.parse(target));
        await Future.delayed(const Duration(seconds: 3));
        // If the site sent us elsewhere, fall through and click the card.
        if (await _c.currentUrl() == target) {
          _fast = true;
          return;
        }
      }
      // The dashboard can take a few seconds to draw, so try several times.
      Object res = '';
      for (var i = 0; i < 8; i++) {
        res = await _c.runJavaScriptReturningResult(_goJs);
        if (res.toString().contains('clicked')) break;
        await Future.delayed(const Duration(seconds: 1));
      }
      _addLog('virtual-q: $res');
      if (res.toString().contains('clicked')) {
        _fast = true;
        if (mounted) setState(() => _status = 'Opening Virtual-Q...');
        // Continue as soon as the date box appears instead of a fixed wait.
        for (var i = 0; i < 20; i++) {
          final ready = await _c.runJavaScriptReturningResult(
              "document.querySelector('mat-datepicker-toggle button, input.mat-datepicker-input, input[matinput]') ? 1 : 0");
          if (ready.toString().contains('1')) break;
          await Future.delayed(const Duration(milliseconds: 300));
        }
      }
    } catch (e) {
      _addLog('virtual-q error: $e');
    }
  }

  Future<void> _startService() async {
    try {
      final perm = await FlutterForegroundTask.checkNotificationPermission();
      if (perm != NotificationPermission.granted) {
        await FlutterForegroundTask.requestNotificationPermission();
      }
      if (!await FlutterForegroundTask.isIgnoringBatteryOptimizations) {
        await FlutterForegroundTask.requestIgnoreBatteryOptimization();
      }
      FlutterForegroundTask.init(
        androidNotificationOptions: AndroidNotificationOptions(
          channelId: 'ayyappa_alert',
          channelName: 'Ayyappa Alert',
          channelImportance: NotificationChannelImportance.HIGH,
          priority: NotificationPriority.HIGH,
          onlyAlertOnce: false,
        ),
        iosNotificationOptions: const IOSNotificationOptions(),
        foregroundTaskOptions: ForegroundTaskOptions(
          eventAction: ForegroundTaskEventAction.nothing(),
          allowWakeLock: true,
          allowWifiLock: true,
        ),
      );
      if (await FlutterForegroundTask.isRunningService) {
        await _notify('Ayyappa Alert is monitoring', 'Tap to open');
      } else {
        await FlutterForegroundTask.startService(
          serviceId: 256,
          serviceTypes: [ForegroundServiceTypes.specialUse],
          notificationTitle: 'Ayyappa Alert is monitoring',
          notificationText: 'Tap to open',
          callback: startCallback,
        );
      }
    } catch (e) {
      _addLog('background service error: $e');
    }
  }

  Future<void> _notify(String title, String text) async {
    try {
      await FlutterForegroundTask.updateService(
        notificationTitle: title,
        notificationText: text,
      );
    } catch (e) {
      _addLog('notification error: $e');
    }
  }

  Future<void> _start({bool waitFirst = false}) async {
    if (_monitoring) return;
    _loginTries = 0;
    _fastTries = 0;
    _skipReload = true;
    _qUrl = await _store.read(key: 'qurl');
    await _startService();
    setState(() {
      _monitoring = true;
      _status = 'Monitoring started';
    });
    _addLog('monitor start, every $_intervalSec s');
    if (waitFirst) _skipReload = false;
    _loop(++_run, waitFirst);
  }

  void _stop() {
    FlutterForegroundTask.stopService();
    setState(() {
      _monitoring = false;
      _status = 'Monitoring stopped';
    });
    _addLog('monitor stop');
    WakelockPlus.disable();
  }

  Future<void> _loop(int run, bool waitFirst) async {
    bool active() => _monitoring && mounted && run == _run;
    if (waitFirst) {
      for (var i = 0; i < _intervalSec && active(); i++) {
        await Future.delayed(const Duration(seconds: 1));
      }
    }
    while (active()) {
      _fast = false;
      await _cycle();
      var wait = _intervalSec;
      if (_fast && _fastTries < 3) {
        _fastTries++;
        _skipReload = true;
        wait = 0;
      }
      if (active() && wait > 0) _addLog('next check in $wait s');
      for (var i = 0; i < wait && active(); i++) {
        await Future.delayed(const Duration(seconds: 1));
      }
    }
  }

  // True when the website shows its own error page (for example CloudFront 403).
  Future<bool> _pageError() async {
    try {
      final r = await _c.runJavaScriptReturningResult(
          "(document.body && /403 ERROR|could not be satisfied|Request blocked/i.test(document.body.innerText || '')) ? 1 : 0");
      return r.toString().contains('1');
    } catch (_) {
      return false;
    }
  }

  // Reloads every 10 seconds until the error page is gone. Gives up after
  // 30 tries (5 minutes) so the website is not hit again and again.
  Future<bool> _retryError() async {
    const maxTries = 30;
    for (var i = 1; i <= maxTries && _monitoring && mounted; i++) {
      _addLog('website error page, retry $i of $maxTries in 10 s');
      if (mounted) {
        setState(() => _status = 'Website error. Retry $i of $maxTries in 10 s');
      }
      for (var t = 0; t < 10 && _monitoring && mounted; t++) {
        await Future.delayed(const Duration(seconds: 1));
      }
      if (!_monitoring || !mounted) return false;
      try {
        _pageDone = Completer<void>();
        await _c.reload();
        await _pageDone!.future.timeout(const Duration(seconds: 30));
      } catch (_) {
        _addLog('page load timeout during retry');
        continue;
      }
      await Future.delayed(const Duration(seconds: 2));
      if (!await _pageError()) {
        _addLog('website back after $i retries');
        return true;
      }
    }
    if (_monitoring) {
      _needUser('Website keeps blocking. Open it yourself and try later.');
    }
    return false;
  }

  Future<void> _cycle() async {
    if (isExpired()) {
      _addLog('app expired');
      _monitoring = false;
      FlutterForegroundTask.stopService();
      WakelockPlus.disable();
      if (mounted) {
        Navigator.pushAndRemoveUntil(context,
            MaterialPageRoute(builder: (_) => const ExpiredPage()), (_) => false);
      }
      return;
    }
    _cycles++;
    setState(() => _status = 'Check #$_cycles running...');
    _pageDone = Completer<void>();

    _addLog('check #$_cycles start');
    final reloaded = !_skipReload;
    try {
      if (_skipReload) {
        _skipReload = false;
      } else {
        await _c.reload();
        await _pageDone!.future.timeout(const Duration(seconds: 30));
        _addLog('page reloaded');
      }
    } catch (_) {
      _addLog('page load timeout');
      return;
    }

    // A fast follow-up check did not reload, so it needs only a short pause.
    await Future.delayed(Duration(milliseconds: reloaded ? 2000 : 500));
    if (!_monitoring) return;

    if (await _pageError()) {
      if (!await _retryError()) return;
    }

    _report = Completer<Map<String, dynamic>>();

    try {
      await _c.runJavaScript(_js);
      _addLog('reading page');
      await _c
          .runJavaScript('window.__sb.scan(${jsonEncode(widget.months)}, ${jsonEncode(widget.colors)}, ${jsonEncode(widget.slot)});');
      final r = await _report!.future.timeout(const Duration(seconds: 180));
      _handle(r);
      if (r['state'] == 'login') {
        await _autoLogin();
      } else if (r['state'] == 'no_calendar') {
        await _goVirtualQ();
      } else if (r['state'] == 'stuck') {
        // The site's loading spinner never ended. Reloading and checking again fixes it.
        if (_stuckTries < 3) {
          _stuckTries++;
          await Future.delayed(const Duration(seconds: 2));
          if (_monitoring) await _cycle();
        } else {
          _stuckTries = 0;
          _addLog('spinner still stuck, will retry next check');
        }
      } else if (r['state'] == 'ok') {
        _stuckTries = 0;
        _loginTries = 0;
        _fastTries = 0;
        final url = await _c.currentUrl();
        if (url != null) {
          _qUrl = url;
          await _store.write(key: 'qurl', value: url);
        }
      }
    } catch (e) {
      _addLog('cycle error: $e');
      if (mounted) setState(() => _status = 'Check #$_cycles failed');
    }
  }

  void _handle(Map<String, dynamic> r) {
    final state = (r['state'] ?? '?').toString();

    if (state == 'login') {
      _status = 'Login page, signing in...';
      _addLog('login needed');
    } else if (state == 'no_calendar') {
      _status = 'Calendar not found. Open the Virtual-Q page.';
      _addLog('no calendar: ${jsonEncode(r['diag'])}');
    } else if (state == 'stuck') {
      _status = 'Page spinner stuck. Reopening...';
      _addLog('spinner stuck on ${r['diag']}, reopening Virtual-Q');
    } else if (state == 'error') {
      _addLog('js error: ${r['diag']}');
    } else if (state == 'ok') {
      final months = (r['months'] as List).cast<Map<String, dynamic>>();
      final sb = StringBuffer();
      final hits = <String>[];

      for (final m in months) {
        sb.write(
            '${m['label']}: red ${m['red']}, green ${m['green']}, other ${m['other']}, plain ${m['plain']}, grey ${m['disabled']}; ');

        for (final d in (m['hitDays'] as List)) {
          hits.add('${m['label']} $d');
        }
      }

      final sr = ((r['slotResults'] as List?) ?? []).cast<Map<String, dynamic>>();
      for (final x in sr) {
        final slots = (x['slots'] as List).cast<Map<String, dynamic>>();
        _addLog('${x['date']}: ${slots.length} of ${x['total']} slots qualify');
        _addLog('slots seen: ${x['all']}');
        if (slots.isNotEmpty) {
          hits.add('${x['date']}: ' +
              slots.map((v) => '${v['time']} (${v['count']})').join(', '));
        }
      }
      for (final n in ((r['notes'] as List?) ?? [])) {
        _addLog('note: $n');
      }

      final summary = sb.toString();

      _addLog(summary);

      final sample = (r['sample'] ?? '').toString();

      if (!_sampleLogged && sample.isNotEmpty) {
        _sampleLogged = true;
        _addLog('sample cell: $sample');
      }

      if (hits.isNotEmpty) {
        _trigger(hits.join('\n'));
        return;
      }

      _addLog('check #$_cycles: no availability');
      _status = 'Check #$_cycles at ${TimeOfDay.now().format(context)}: no availability';
    }

    if (mounted) setState(() {});
  }

  void _trigger(String text) {
    _monitoring = false;
    _alarm = true;
    _hitText = text;
    _addLog('HIT: $text');
    _notify('TICKETS AVAILABLE!', text);

    _sound(loop: true);
    if (mounted) setState(() {});
    if (widget.slot != null) _runBooking();
  }

  void _stopAlarm() {
    _addLog('alarm stopped');
    _player.stop();
    WakelockPlus.disable();

    setState(() {
      _alarm = false;
      _status = 'Alarm stopped. Next check in $_intervalSec s. Tap Stop to book.';
    });
    _start(waitFirst: true);
  }

  void _showLog() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (_) => SizedBox(
        height: MediaQuery.of(context).size.height * 0.8,
        child: Column(
          children: [
            Align(
              alignment: Alignment.centerRight,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextButton(
                    onPressed: () {
                      _log.clear();
                      _addLog('log cleared');
                      Navigator.pop(context);
                    },
                    child: const Text('Clear'),
                  ),
                  TextButton(
                    onPressed: () => Clipboard.setData(
                        ClipboardData(text: _log.join('\n'))),
                    child: const Text('Copy log'),
                  ),
                ],
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                reverse: true,
                padding: const EdgeInsets.all(8),
                child: SelectableText(
                  _log.isEmpty ? '(empty)' : _log.join('\n'),
                  style: const TextStyle(fontSize: 11),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Stack(
          children: [
            Column(
              children: [
                Container(
                  width: double.infinity,
                  color: const Color(0xFF2F1D44),
                  padding: const EdgeInsets.all(8),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          _status,
                          style: const TextStyle(
                              color: Colors.white, fontSize: 13),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.key, color: Colors.white),
                        onPressed: _editLogin,
                      ),
                    ],
                  ),
                ),
                Expanded(child: WebViewWidget(controller: _c)),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Row(
                    children: [
                      IconButton(
                        icon: const Icon(Icons.arrow_back),
                        onPressed: () => _c.goBack(),
                      ),
                      Expanded(
                        child: FilledButton(
                          onPressed: _monitoring ? _stop : () => _start(),
                          child: Text(_monitoring ? 'Stop' : 'Start'),
                        ),
                      ),
                      const SizedBox(width: 6),
                      OutlinedButton(
                        onPressed: _showLog,
                        child: const Text('Log'),
                      ),
                      const SizedBox(width: 6),
                      DropdownButton<int>(
                        value: _intervalSec,
                        items: const [5, 10, 15, 20, 30, 45, 60]
                            .map((v) => DropdownMenuItem(
                                  value: v,
                                  child: Text('${v}s'),
                                ))
                            .toList(),
                        onChanged: (v) {
                          if (v != null) {
                            _addLog('interval changed to $v s');
                            setState(() => _intervalSec = v);
                            _store.write(key: 'interval', value: v.toString());
                          }
                        },
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (_alarm)
              Positioned.fill(
                child: Container(
                  color: Colors.red.shade700,
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Text(
                        'TICKETS AVAILABLE!',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 32,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        _hitText,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 18,
                        ),
                      ),
                      const SizedBox(height: 32),
                      FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: Colors.white,
                          foregroundColor: Colors.red.shade900,
                        ),
                        onPressed: _stopAlarm,
                        child: const Padding(
                          padding: EdgeInsets.all(12),
                          child: Text(
                            'Stop alarm',
                            style: TextStyle(fontSize: 20),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// Runs after an alarm, on the booking form. Chooses Self/Others, selects the
// saved pilgrims, sets every "No" option, then taps Add to Wishlist.
const String _bookJs = r'''(async function(names, need){
  const sleep = ms => new Promise(r => setTimeout(r, ms));
  const vis = e => { const r = e.getBoundingClientRect(); return r.width > 4 && r.height > 4; };
  const txt = e => (e.textContent || e.value || '').replace(/\s+/g, ' ').trim();
  const norm = s => (s || '').toLowerCase().replace(/[^a-z0-9]+/g, ' ').trim();
  const notes = [];
  const done = (ok, msg) => {
    try { Report.postMessage(JSON.stringify({ state: 'book', ok: ok, msg: msg + (notes.length ? ' [' + notes.join('; ') + ']' : '') })); } catch (e) {}
  };
  const btns = () => Array.from(document.querySelectorAll('button,input[type=button],input[type=submit],a.btn')).filter(vis);
  const btn = re => btns().find(b => re.test(txt(b)));
  const diag = () => 'buttons: ' + btns().map(txt).slice(0, 12).join(' | ');
  const dlgSel = '.modal.show,[role=dialog],.mat-dialog-container,.cdk-overlay-pane';
  const radioLabel = r => {
    const l = r.closest('label,mat-radio-button,.mat-radio-button,.form-check');
    return norm(l ? txt(l) : txt(r.parentElement || r));
  };
  const clickRadio = r => {
    const host = r.closest('label') || (r.closest('.mat-radio-button') && r.closest('.mat-radio-button').querySelector('.mat-radio-label')) || r;
    host.click();
  };
  try {
    const dateIn = Array.from(document.querySelectorAll('input')).find(i => /^\d{1,2}-\d{1,2}-\d{4}$/.test((i.value || '').trim()));
    if (!dateIn) return done(false, 'no date selected on the form');

    const els = Array.from(document.querySelectorAll('body *')).filter(e => /^Availability\s*:\s*\d+$/i.test(txt(e)) && vis(e));
    const inner = els.filter(e => !els.some(o => o !== e && e.contains(o)));
    const isGreen = e => {
      for (let p = e, k = 0; p && k < 3; p = p.parentElement, k++){
        const m = (getComputedStyle(p).backgroundColor || '').match(/\d+/g);
        if (m && m.length >= 3 && !(m.length > 3 && Number(m[3]) === 0)){
          const r = +m[0], g = +m[1], b = +m[2];
          if (g > r + 20 && g > b + 20) return true;
        }
      }
      return false;
    };
    const slots = inner.map(e => ({ e: e, n: parseInt(txt(e).replace(/\D/g, ''), 10), g: isGreen(e) })).filter(x => x.n >= 1);
    const anyG = slots.some(x => x.g);
    const pick = slots.filter(x => (!anyG || x.g) && x.n >= (need || 1))[0];
    if (!pick) return done(false, 'no slot with enough availability on the form');
    const host = pick.e.closest('label,button,[role=radio],[class*=slot i]') || pick.e;
    host.click();
    await sleep(900);
    notes.push('slot selected (' + pick.n + ')');

    const want = names.length ? 'others' : 'self';
    const radios = Array.from(document.querySelectorAll('input[type=radio]'));
    const who = radios.find(r => radioLabel(r).indexOf(want) === 0);
    if (who && !who.checked) { clickRadio(who); await sleep(700); notes.push('chose ' + want); }

    if (names.length){
      const sp = btn(/select pilgrim/i);
      if (!sp) return done(false, 'Select Pilgrim button not found. ' + diag());
      sp.click();
      let dlg = null;
      for (let i = 0; i < 20 && !dlg; i++){
        await sleep(300);
        dlg = Array.from(document.querySelectorAll(dlgSel)).find(vis) || null;
      }
      const scope = dlg || document;
      await sleep(600);
      const boxes = Array.from(scope.querySelectorAll('input[type=checkbox]'));
      const missing = [];
      let picked = 0;
      for (const n of names){
        const w = norm(n);
        let hit = null;
        for (const cb of boxes){
          let p = cb;
          for (let k = 0; k < 6 && p; k++){
            p = p.parentElement;
            if (!p || p.querySelectorAll('input[type=checkbox]').length > 1) break;
            if (norm(txt(p)).indexOf(w) >= 0){ hit = cb; break; }
          }
          if (hit) break;
        }
        if (!hit){ missing.push(n); continue; }
        if (!hit.checked){
          const host = hit.closest('label') || (hit.closest('.mat-checkbox') && hit.closest('.mat-checkbox').querySelector('label')) || hit;
          host.click();
          await sleep(300);
        }
        picked++;
      }
      if (missing.length){
        const shown = (dlg ? txt(dlg) : txt(document.body)).slice(0, 160);
        return done(false, 'pilgrim not found: ' + missing.join(', ') + '. Page shows: ' + shown + '. ' + diag());
      }
      if (dlg){
        const ok = btns().filter(b => dlg.contains(b) && /^(ok|done|submit|confirm|save|add|select|proceed|continue)\b/i.test(txt(b)) && !/cancel|close|add pilgrim|select pilgrim/i.test(txt(b))).pop();
        if (!ok) return done(false, 'confirm button not found in pilgrim list. ' + diag());
        ok.click();
        for (let i = 0; i < 15; i++){
          await sleep(300);
          if (!Array.from(document.querySelectorAll(dlgSel)).some(vis)) break;
        }
      }
      notes.push(picked + ' pilgrims selected');
    }

    let nos = 0;
    for (const r of Array.from(document.querySelectorAll('input[type=radio]'))){
      if (radioLabel(r) === 'no'){
        if (!r.checked){ clickRadio(r); await sleep(250); }
        nos++;
      }
    }
    notes.push(nos + ' No options set');

    const w = btn(/add to wishlist/i);
    if (!w) return done(false, 'Add to Wishlist button not found. ' + diag());
    if (w.disabled || /disabled/i.test(w.className || '') || w.getAttribute('aria-disabled') === 'true'){
      return done(false, 'Add to Wishlist is disabled, form not complete');
    }
    w.click();
    return done(true, 'Add to Wishlist tapped');
  } catch (e) {
    return done(false, 'error: ' + e);
  }
})''';

// Runs on the booking page. Sets the Clean Sabarimala option to No and fills
// empty nominee fields. It never presses a submit button.
const String _fillJs = r'''
(function(n, a, r){
  var out = [];
  function setVal(el, v){
    var proto = el.tagName === 'SELECT' ? HTMLSelectElement.prototype : HTMLInputElement.prototype;
    Object.getOwnPropertyDescriptor(proto, 'value').set.call(el, v);
    ['input', 'change', 'blur'].forEach(function(t){
      el.dispatchEvent(new Event(t, {bubbles: true}));
    });
  }
  Array.from(document.querySelectorAll('input[type=radio]')).forEach(function(rd){
    var lab = ((rd.closest('label') || rd.parentElement || {}).textContent || '').trim();
    if (lab !== 'No' || rd.checked) return;
    var p = rd.parentElement;
    for (var i = 0; i < 6 && p; i++, p = p.parentElement){
      if (/Clean Sabarimala/i.test(p.textContent || '')){
        if (p.querySelectorAll('input[type=radio]').length === 2){
          rd.click();
          out.push('clean project set to No');
        }
        break;
      }
    }
  });
  if (n){
    var th = Array.from(document.querySelectorAll('th')).find(function(e){
      return /Nominee Name/i.test(e.textContent || '');
    });
    var table = th ? th.closest('table') : null;
    if (table){
      var done = 0, missing = false;
      Array.from(table.querySelectorAll('tbody tr')).forEach(function(tr){
        var ins = Array.from(tr.querySelectorAll('input')).filter(function(i){
          return !i.disabled && !i.readOnly && ['text', 'number', 'tel', ''].indexOf(i.getAttribute('type') || '') >= 0;
        });
        var sel = tr.querySelector('select');
        if (ins[0] && ins[0].value !== n){ setVal(ins[0], n); done++; }
        if (ins[1] && ins[1].value !== a){ setVal(ins[1], a); done++; }
        if (sel){
          var want = r.toLowerCase();
          var opt = Array.from(sel.options).find(function(o){
            return (o.textContent || '').trim().toLowerCase() === want;
          });
          if (!opt){ missing = true; }
          else if (sel.value !== opt.value){ setVal(sel, opt.value); done++; }
        }
      });
      if (done) out.push('nominee fields filled: ' + done);
      if (missing) out.push('relationship option not found: ' + r);
    }
  }
  return out.length ? out.join(', ') : 'none';
})''';

// Clicks the innermost visible element whose text is Virtual-Q (the dashboard
// card is a plain box, so any tag is allowed; the click bubbles up to it).
const String _goJs = r'''
(function(){
  var re = /virtual[\s-]*q/i;
  var list = Array.from(document.querySelectorAll('body *')).filter(function(e){
    var t = (e.textContent || '').trim();
    if (t.length > 30 || !re.test(t)) return false;
    if (Array.from(e.children).some(function(c){ return re.test(c.textContent || ''); })) return false;
    var r = e.getBoundingClientRect();
    return r.width > 8 && r.height > 8;
  });
  if (!list.length) return 'not found: ' + location.hash;
  list[0].click();
  return 'clicked';
})();
''';

// Page script: opens the Virtual-Q date calendar, reads the colour of every
// day cell for several months, and reports back through the "Report" channel.
// red = full (ignored), green or any other coloured cell = alert.

const String _js = r'''
(function(){
  if (window.__sb && window.__sb.v === 1) return;

  const sleep = ms => new Promise(r => setTimeout(r, ms));

  const send = o => {
    try {
      Report.postMessage(JSON.stringify(o));
    } catch(e){}
  };

  const vis = el => {
    const r = el.getBoundingClientRect();
    return r.width > 8 && r.height > 8;
  };

  function loginShown(){
    if ((location.hash || '').toLowerCase().indexOf('login') >= 0) return true;
    const pw = document.querySelector('input[type=password]');
    return !!(pw && vis(pw));
  }

  function cells(){
    return Array.from(
      document.querySelectorAll('td[role=gridcell], .mat-calendar-body-cell')
    ).filter(vis);
  }

  function diag(){
    const items = Array.from(
      document.querySelectorAll('button,input,[role=button]')
    ).filter(vis).slice(0, 20)
      .map(b =>
        b.tagName + '|' +
        (b.getAttribute('aria-label') || '') + '|' +
        (b.className + '').slice(0, 40) + '|' +
        (b.placeholder || '')
      );

    return {
      url: location.hash,
      items: items,
      text: (document.body.innerText || '').slice(0, 150)
    };
  }

  async function openCal(){
    if (cells().length) return true;

    const sels = [
      'mat-datepicker-toggle button',
      '.mat-datepicker-toggle button',
      'button[aria-label*="calendar" i]',
      'button[aria-label*="date" i]',
      'input.mat-datepicker-input',
      'input[matinput]',
      'input[placeholder*="date" i]'
    ];

    for (const s of sels){
      const els = Array.from(document.querySelectorAll(s)).filter(vis);

      for (const el of els.slice(0, 2)){
        el.click();

        for (let i = 0; i < 6; i++){
          await sleep(400);
          if (cells().length) return true;
        }
      }
    }

    return false;
  }

  function rgba(s){
    const m = (s || '').match(/rgba?\(([^)]+)\)/);
    if (!m) return null;

    const p = m[1].split(',').map(x => parseFloat(x));

    return {
      r: p[0],
      g: p[1],
      b: p[2],
      a: p.length > 3 ? p[3] : 1
    };
  }

  function bgOf(td){
    const chain = [td].concat(
      Array.from(td.querySelectorAll('*')).slice(0, 4)
    );

    for (const e of chain){
      const c = rgba(getComputedStyle(e).backgroundColor);

      if (c && c.a > 0.05) return c;
    }

    return null;
  }

  function kind(c){
    if (!c) return 'plain';

    const mx = Math.max(c.r, c.g, c.b);
    const mn = Math.min(c.r, c.g, c.b);

    if (mx - mn < 30) return 'plain';

    if (c.r > 170 && c.g < 110 && c.b < 110) return 'red';

    if (c.g > 110 && c.g > c.r + 25 && c.g > c.b + 25) {
      return 'green';
    }

    return 'other';
  }

  function isDisabled(e){
    return e.matches('.mat-calendar-body-disabled,[aria-disabled=true]') ||
      !!e.querySelector(
        '.mat-calendar-body-disabled,[aria-disabled=true],button[disabled]'
      );
  }

  function monthLabel(){
    const l = document.querySelector('.mat-calendar-body-label');

    if (l && l.textContent.trim()) return l.textContent.trim();

    const p = document.querySelector('.mat-calendar-period-button');

    return p ? p.textContent.trim() : '?';
  }

  let alertOn = ['green', 'other'];

  function scanMonth(){
    let list = Array.from(
      document.querySelectorAll('td[role=gridcell]')
    );

    if (!list.length) {
      list = Array.from(
        document.querySelectorAll('.mat-calendar-body-cell')
      );
    }

    list = list.filter(e =>
      /^\s*\d{1,2}\s*$/.test(e.textContent || '') && vis(e)
    );

    list = list.filter(e =>
      !list.some(o => o !== e && o.contains(e))
    );

    const out = {
      label: monthLabel(),
      red: 0,
      green: 0,
      other: 0,
      plain: 0,
      disabled: 0,
      hitDays: [],
      dates: []
    };

    let sample = '';

    list.forEach(e => {
      const day = (e.textContent || '').replace(/\D/g, '');
      const k = kind(bgOf(e));

      const sel =
        e.getAttribute('aria-selected') === 'true' ||
        !!e.querySelector('[aria-selected=true]');

      let hit = false;
      if (k === 'red'){
        out.red++;
        if (!sample) sample = e.outerHTML.slice(0, 300);
        hit = true;
      }
      else if (k === 'green'){
        out.green++;
        hit = true;
      }
      else if (k === 'other' && !sel){
        out.other++;
        hit = true;
      }
      else if (isDisabled(e)){
        out.disabled++;
      }
      else {
        out.plain++;
      }
      if (hit && alertOn.indexOf(k) >= 0){
        if (k === 'red') out.hitDays.push(day);
        out.dates.push({ day: day, kind: k });
      }
    });

    return {
      out: out,
      sample: sample
    };
  }

  function nextBtn(){
    return document.querySelector(
      '.mat-calendar-next-button, button[aria-label*="next month" i], button[aria-label*="next" i]'
    );
  }

  function calText(){
    const p = document.querySelector('.mat-calendar-period-button');
    return ((p ? p.textContent : '') + ' | ' + monthLabel()).toUpperCase();
  }
  // Month shown now, as year * 12 + month, or null if it cannot be read.
  function shownIdx(fallbackIdx){
    const t = calText();
    const m = t.match(/JAN|FEB|MAR|APR|MAY|JUN|JUL|AUG|SEP|OCT|NOV|DEC/);
    if (!m) return null;
    const names = 'JANFEBMARAPRMAYJUNJULAUGSEPOCTNOVDEC';
    const mon = names.indexOf(m[0]) / 3;
    const y = t.match(/20\d\d/);
    if (y) return Number(y[0]) * 12 + mon;
    const base = Math.floor(fallbackIdx / 12) * 12 + mon;
    return base < fallbackIdx - 1 ? base + 12 : base;
  }
  async function goTo(target, nowIdx){
    for (let i = 0; i < 24; i++){
      await sleep(500);
      const cur = shownIdx(nowIdx);
      if (cur === null) return false;
      if (cur === target) return true;
      const b = cur < target ? nextBtn() : prevBtn();
      if (!b || b.disabled) return false;
      b.click();
    }
    return false;
  }
  function prevBtn(){
    return document.querySelector(
      '.mat-calendar-previous-button, button[aria-label*="previous month" i], button[aria-label*="prev" i]'
    );
  }
  function closeCal(){
    const bd = document.querySelector('.cdk-overlay-backdrop');
    if (bd) bd.click();
  }

  // ---- booking form helpers: pick a date, pick the route, read the slots ----
  function setSel(el, v){
    Object.getOwnPropertyDescriptor(HTMLSelectElement.prototype, 'value').set.call(el, v);
    ['input', 'change', 'blur'].forEach(function(t){
      el.dispatchEvent(new Event(t, {bubbles: true}));
    });
  }
  function norm(t){ return (t || '').replace(/\s+/g, ' ').trim().toLowerCase(); }
  async function pickDay(day){
    const list = Array.from(document.querySelectorAll('td[role=gridcell]')).filter(function(e){
      return vis(e) && (e.textContent || '').trim() === String(day) && !isDisabled(e);
    });
    if (!list.length) return false;
    (list[0].querySelector('.mat-calendar-body-cell-content') || list[0]).click();
    return true;
  }
  async function pickRoute(label){
    const want = norm(label);
    for (let i = 0; i < 20; i++){
      const s = Array.from(document.querySelectorAll('select')).find(function(x){
        return Array.from(x.options).some(function(o){ return /Kms/i.test(o.textContent || ''); });
      });
      if (s){
        const opt = Array.from(s.options).find(function(o){ return norm(o.textContent) === want; }) ||
          Array.from(s.options).find(function(o){ return norm(o.textContent).indexOf(want.split(' - ')[0]) === 0; });
        if (!opt) return false;
        if (s.value !== opt.value) setSel(s, opt.value);
        return true;
      }
      await sleep(300);
    }
    return false;
  }
  function readSlots(){
    const els = Array.from(document.querySelectorAll('body *')).filter(function(e){
      return /^Availability\s*:\s*\d+$/i.test((e.textContent || '').trim()) && vis(e);
    });
    const inner = els.filter(function(e){ return !els.some(function(o){ return o !== e && e.contains(o); }); });
    return inner.map(function(e){
      const count = parseInt((e.textContent || '').replace(/\D/g, ''), 10);
      let c = bgOf(e);
      if (!c && e.parentElement) c = bgOf(e.parentElement);
      let time = '?';
      let p = e;
      for (let i = 0; i < 4 && p; i++, p = p.parentElement){
        const m = (p.textContent || '').match(/\d{1,2}:\d{2}\s*-\s*\d{1,2}:\d{2}/);
        if (m){ time = m[0].replace(/\s+/g, ''); break; }
      }
      return { time: time, count: count, color: kind(c) };
    });
  }
  async function waitSlots(prev){
    let last = '', stable = 0, same = 0;
    for (let i = 0; i < 40; i++){
      await sleep(400);
      const s = readSlots();
      const sig = JSON.stringify(s);
      if (!s.length) continue;
      if (sig === prev){ if (++same >= 6) return s; continue; }
      if (sig === last){ if (++stable >= 2) return s; }
      else { last = sig; stable = 0; }
    }
    const fin = readSlots();
    if (!fin.length) return null;
    return fin;
  }
  function spinning(){
    return Array.from(document.querySelectorAll(
      '[class*=spinner i],[class*=loader i],[class*=loading i],[class*=overlay i]'
    )).some(vis);
  }
  async function checkDate(c, route, nowIdx){
    if (!(await openCal())) return { err: 'calendar did not open' };
    if (!(await goTo(c.t, nowIdx))) return { err: 'month not found' };
    const prev = JSON.stringify(readSlots());
    if (!(await pickDay(c.day))) return { err: 'date not clickable' };
    await sleep(800);
    if (!(await pickRoute(route))) return { err: 'route not found' };
    const sl = await waitSlots(prev);
    if (sl === null) return { err: 'stuck' };
    return { slots: sl };
  }

  async function scan(want, colors, opts){
    if (colors) alertOn = colors;
    try {
      if (loginShown()){
        send({ state: 'login' });
        return;
      }

      const opened = await openCal();

      if (!opened){
        send({
          state: 'no_calendar',
          diag: diag()
        });
        return;
      }

      // Work out which year each wanted month belongs to (the next one coming),
      // then move forward or back to exactly those months and no others.
      const NAMES = ['JAN','FEB','MAR','APR','MAY','JUN','JUL','AUG','SEP','OCT','NOV','DEC'];
      const now = new Date();
      const nowIdx = now.getFullYear() * 12 + now.getMonth();
      const targets = want.map(k => {
        const m = NAMES.indexOf(k);
        return (now.getFullYear() + (m < now.getMonth() ? 1 : 0)) * 12 + m;
      }).sort((x, y) => x - y);

      const months = [];
      const found = [];
      let sample = '';

      for (const t of targets){
        if (!(await goTo(t, nowIdx))) continue;
        const m = scanMonth();
        m.out.label = NAMES[t % 12] + ' ' + Math.floor(t / 12);
        m.out.t = t;
        months.push(m.out);
        if (m.out.hitDays.length) found.push(t);  // red test dates only
        if (!sample) sample = m.sample;
      }

      if (!months.length){
        send({ state: 'error', diag: 'selected month not in calendar: ' + calText() });
        return;
      }

      // Green dates: open each one, pick the route and read the slot counts.
      const slotResults = [];
      const notes = [];
      if (opts && opts.route){
        // Slot check is on: a date alone does not ring the alarm, its slots decide.
        months.forEach(function(m){ m.hitDays = []; });
        const cands = [];
        months.forEach(function(m){
          m.dates.forEach(function(d){ cands.push({ t: m.t, day: Number(d.day), label: m.label }); });
        });
        cands.sort(function(a, b){ return a.t - b.t || a.day - b.day; });
        const inRange = cands.filter(function(c){
          const k = c.t * 100 + c.day;
          return (!opts.from || k >= opts.from) && (!opts.to || k <= opts.to);
        });
        if (inRange.length < cands.length) notes.push((cands.length - inRange.length) + ' green dates outside your date range were skipped');
        cands.length = 0;
        inRange.forEach(function(c){ cands.push(c); });
        const list = cands.slice(0, opts.max || 5);
        for (const c of list){
          const r = await checkDate(c, opts.route, nowIdx);
          const date = c.day + ' ' + c.label;
          if (r.err === 'stuck'){ send({ state: 'stuck', diag: date }); return; }
          if (r.err){ notes.push(date + ': ' + r.err); continue; }
          const anyGreen = r.slots.some(function(x){ return x.color === 'green'; });
          const pool = r.slots.filter(function(x){
            return x.count >= 1 && (!anyGreen || x.color === 'green');
          });
          const need = opts.useCount ? Math.max(1, opts.min || 1) : 1;
          const ok = pool.filter(function(x){ return x.count >= need; });
          slotResults.push({ date: date, total: r.slots.length, slots: ok, t: c.t, day: c.day,
            all: r.slots.map(function(x){ return x.time + ' ' + x.count + ' ' + x.color; }).join(', ') });
        }
        if (cands.length > list.length) notes.push('only the first ' + list.length + ' of ' + cands.length + ' green dates were checked');
        // Leave the form on the first date that qualified, ready for booking.
        const first = slotResults.find(function(x){ return x.slots.length; });
        if (first) await checkDate({ t: first.t, day: first.day }, opts.route, nowIdx);
      } else {
        months.forEach(function(m){
          m.dates.forEach(function(d){ m.hitDays.push(d.day); });
        });
      }

      // On a red (test) hit, leave the calendar on that month. Otherwise close it.
      if (found.length) await goTo(found[0], nowIdx);
      else closeCal();

      send({
        state: 'ok',
        months: months,
        sample: sample,
        slotResults: slotResults,
        notes: notes
      });
    }
    catch (e){
      send({
        state: 'error',
        diag: String(e)
      });
    }
  }

  window.__sb = {
    v: 1,
    scan: scan
  };
})();
''';
