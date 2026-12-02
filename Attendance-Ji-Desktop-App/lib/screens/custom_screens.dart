import 'package:flutter/material.dart';

import '../core/app_state.dart';
import '../core/db.dart';
import '../core/store.dart';
import '../core/util.dart';
import '../ui.dart';
import '../widgets.dart';

/// One big button: check in when you arrive, check out when you leave (works offline).
class CheckInScreen extends StatefulWidget {
  const CheckInScreen({super.key});
  @override
  State<CheckInScreen> createState() => _CheckInScreenState();
}

class _CheckInScreenState extends State<CheckInScreen> {
  Rec? _person, _today;
  bool _loading = true, _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final me = AppState.instance.mobile;
    _person = (await Store.list(tPerson)).where((p) => p.s('mobile') == me).firstOrNull;
    final t = dateStr(today());
    _today = (await Store.list(tAttendance)).where((a) => a.s('date') == t && (a.s('mobile') == me || (_person != null && a.s('personId') == _person!.id))).firstOrNull;
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _punch() async {
    setState(() => _busy = true);
    try {
      final now = hm(DateTime.now());
      final app = AppState.instance;
      if (_today == null) {
        final data = await finalizeAttendance({
          'date': dateStr(today()), 'personId': _person?.id ?? '', 'who': _person?.s('name') ?? app.userName, 'mobile': app.mobile,
          'unitId': _person?.s('unitId') ?? '', 'shiftId': _person?.s('shiftId') ?? '', 'inTime': now, 'outTime': '', 'status': 'Present', 'source': 'App',
        });
        await Store.save(tAttendance, data: data, summary: 'Check-in: ${app.userName} $now');
        if (mounted) toast(context, 'Checked in at $now');
      } else {
        final data = await finalizeAttendance({..._today!.data, 'outTime': now});
        await Store.save(tAttendance, id: _today!.id, data: data, summary: 'Check-out: ${app.userName} $now');
        if (mounted) toast(context, 'Checked out at $now');
      }
      await _load();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final inT = _today?.s('inTime') ?? '', outT = _today?.s('outTime') ?? '';
    final done = inT.isNotEmpty && outT.isNotEmpty;
    return SkyScaffold(
      appBar: AppBar(title: const Text('Check in / out')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(padding: const EdgeInsets.all(24), children: [
              Text(fmtDate(dateStr(today())), textAlign: TextAlign.center, style: serif(26)),
              const SizedBox(height: 4),
              Text(_person == null ? 'No people record has your mobile number - your attendance is saved under your name.' : '${_person!.s('name')} · ${_person!.s('shiftName')}',
                  textAlign: TextAlign.center, style: TextStyle(color: Theme.of(context).colorScheme.outline, fontSize: 13)),
              const SizedBox(height: 28),
              Center(
                child: SizedBox(
                  width: 190, height: 190,
                  child: FilledButton(
                    style: FilledButton.styleFrom(shape: const CircleBorder(), backgroundColor: done ? Colors.grey : (inT.isEmpty ? const Color(0xFF2EA66B) : const Color(0xFFF08A24))),
                    onPressed: done || _busy ? null : _punch,
                    child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                      Icon(done ? Icons.task_alt_rounded : Icons.fingerprint_rounded, size: 56),
                      const SizedBox(height: 6),
                      Text(done ? 'Done for today' : (inT.isEmpty ? 'Check in' : 'Check out'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                    ]),
                  ),
                ),
              ),
              const SizedBox(height: 28),
              RowCard(child: Padding(padding: const EdgeInsets.all(16), child: Column(children: [
                _row('In time', inT.isEmpty ? '-' : inT),
                _row('Out time', outT.isEmpty ? '-' : outT),
                _row('Hours', (_today?.s('hours') ?? '').isEmpty ? '-' : _today!.s('hours')),
                _row('Status', (_today?.s('status') ?? '').isEmpty ? 'Not marked yet' : _today!.s('status')),
              ]))),
            ]),
    );
  }

  Widget _row(String k, String v) => Padding(padding: const EdgeInsets.symmetric(vertical: 5), child: Row(children: [Expanded(child: Text(k)), Text(v, style: const TextStyle(fontWeight: FontWeight.w700))]));
}
