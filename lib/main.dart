import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import 'package:webview_flutter/webview_flutter.dart';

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
        home: const HomePage(),
      );
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  late final WebViewController _c;
  final AudioPlayer _player = AudioPlayer();
  final List<String> _log = [];
  bool _monitoring = false;
  bool _alarm = false;
  String _hitText = '';
  String _status =
      '1) Login avvandi  2) Virtual-Q page open cheyyandi  3) Start nokkandi';
  int _intervalSec = 45;
  int _cycles = 0;
  String _lastSummary = '';
  bool _sampleLogged = false;
  Completer<void>? _pageDone;
  Completer<Map<String, dynamic>>? _report;

  @override
  void initState() {
    super.initState();
    _c = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..addJavaScriptChannel(
        'Report',
        onMessageReceived: (m) {
          try {
            final d = jsonDecode(m.message) as Map<String, dynamic>;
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
    _monitoring = false;
    _player.dispose();
    WakelockPlus.disable();
    super.dispose();
  }

  void _addLog(String s) {
    final n = DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    _log.add('${two(n.hour)}:${two(n.minute)}:${two(n.second)} $s');
    if (_log.length > 200) _log.removeAt(0);
    if (mounted) setState(() {});
  }

  Future<void> _start() async {
    if (_monitoring) return;
    await WakelockPlus.enable();
    setState(() {
      _monitoring = true;
      _status = 'Monitoring start ayindi';
    });
    _addLog('monitor start, every $_intervalSec s');
    _loop();
  }

  void _stop() {
    setState(() {
      _monitoring = false;
      _status = 'Monitoring aagindi';
    });
    _addLog('monitor stop');
    WakelockPlus.disable();
  }

  Future<void> _loop() async {
    while (_monitoring && mounted) {
      await _cycle();
      for (var i = 0; i < _intervalSec && _monitoring && mounted; i++) {
        await Future.delayed(const Duration(seconds: 1));
      }
    }
  }

  Future<void> _cycle() async {
    _cycles++;
    setState(() => _status = 'Check #$_cycles jarugutundi...');
    _pageDone = Completer<void>();

    try {
      await _c.reload();
      await _pageDone!.future.timeout(const Duration(seconds: 30));
    } catch (_) {
      _addLog('page load timeout');
      return;
    }

    await Future.delayed(const Duration(seconds: 4));
    if (!_monitoring) return;

    _report = Completer<Map<String, dynamic>>();

    try {
      await _c.runJavaScript(_js);
      await _c.runJavaScript('window.__sb.scan(3);');
      final r = await _report!.future.timeout(const Duration(seconds: 40));
      _handle(r);
    } catch (e) {
      _addLog('cycle error: $e');
      if (mounted) setState(() => _status = 'Check #$_cycles fail');
    }
  }

  void _handle(Map<String, dynamic> r) {
    final state = (r['state'] ?? '?').toString();

    if (state == 'login') {
      _status = 'Login page vachindi. Malli login avvandi.';
      _addLog('login needed');
      _sound(loop: false);
    } else if (state == 'no_calendar') {
      _status = 'Calendar dorakaledu. Virtual-Q page lo undandi.';
      _addLog('no calendar: ${jsonEncode(r['diag'])}');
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

      final summary = sb.toString();

      if (summary != _lastSummary) {
        _addLog(summary);
        _lastSummary = summary;
      }

      final sample = (r['sample'] ?? '').toString();

      if (!_sampleLogged && sample.isNotEmpty) {
        _sampleLogged = true;
        _addLog('sample cell: $sample');
      }

      if (hits.isNotEmpty) {
        _trigger(hits.join(', '));
        return;
      }

      _status = 'Check #$_cycles: availability ledu';
    }

    if (mounted) setState(() {});
  }

  void _trigger(String text) {
    _monitoring = false;
    _alarm = true;
    _hitText = text;
    _addLog('HIT: $text');

    _sound(loop: true);
    if (mounted) setState(() {});
  }

  void _stopAlarm() {
    _player.stop();
    WakelockPlus.disable();

    setState(() {
      _alarm = false;
      _status = 'Alarm aapesaru. Book chesukondi, malli Start nokkandi.';
    });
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
              child: TextButton(
                onPressed: () =>
                    Clipboard.setData(ClipboardData(text: _log.join('\n'))),
                child: const Text('Copy log'),
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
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
                  child: Text(
                    _status,
                    style: const TextStyle(color: Colors.white, fontSize: 13),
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
                          onPressed: _monitoring ? _stop : _start,
                          child: Text(_monitoring ? 'Stop' : 'Start'),
                        ),
                      ),
                      const SizedBox(width: 6),
                      OutlinedButton(
                        onPressed: () => _trigger('TEST'),
                        child: const Text('Test'),
                      ),
                      IconButton(
                        icon: const Icon(Icons.bug_report),
                        onPressed: _showLog,
                      ),
                      DropdownButton<int>(
                        value: _intervalSec,
                        items: const [30, 45, 60, 120]
                            .map((v) => DropdownMenuItem(
                                  value: v,
                                  child: Text('${v}s'),
                                ))
                            .toList(),
                        onChanged: (v) {
                          if (v != null) {
                            setState(() => _intervalSec = v);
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
      hitDays: []
    };

    let sample = '';

    list.forEach(e => {
      const day = (e.textContent || '').replace(/\D/g, '');
      const k = kind(bgOf(e));

      const sel =
        e.getAttribute('aria-selected') === 'true' ||
        !!e.querySelector('[aria-selected=true]');

      if (k === 'red'){
        out.red++;
        if (!sample) sample = e.outerHTML.slice(0, 300);
      }
      else if (k === 'green'){
        out.green++;
        out.hitDays.push(day);
      }
      else if (k === 'other' && !sel){
        out.other++;
        out.hitDays.push(day);
      }
      else if (isDisabled(e)){
        out.disabled++;
      }
      else {
        out.plain++;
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

  async function scan(n){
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

      const months = [];
      let sample = '';

      for (let i = 0; i < n; i++){
        await sleep(600);

        const m = scanMonth();

        months.push(m.out);

        if (!sample) sample = m.sample;

        if (i < n - 1){
          const b = nextBtn();

          if (!b || b.disabled) break;

          b.click();

          await sleep(500);
        }
      }

      send({
        state: 'ok',
        months: months,
        sample: sample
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
