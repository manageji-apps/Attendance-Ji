import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:attendance_ji/core/app_state.dart';
import 'package:attendance_ji/core/db.dart';
import 'package:attendance_ji/core/report_data.dart';
import 'package:attendance_ji/core/store.dart';
import 'package:attendance_ji/core/util.dart';
import 'package:attendance_ji/screens/dashboard.dart';
import 'package:attendance_ji/screens/forms.dart';
import 'package:attendance_ji/screens/notifications_screen.dart';
import 'package:attendance_ji/screens/reports_screen.dart';
import 'package:attendance_ji/ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

final ids = <String, String>{};
final samples = <String, Map<String, dynamic>>{
    tShift: {"name": "General", "startTime": "09:00", "endTime": "18:00", "graceMinutes": 10, "status": "Active"},
    tPerson: {"name": "Ravi Kumar", "employeeId": "E001", "mobile": "9111111111", "department": "Sales", "status": "Active"},
    tAttendance: {"date": "2026-11-25", "personName": "Ravi Kumar", "inTime": "09:30", "outTime": "18:00", "hours": 8.5, "status": "Late", "source": "App"},
    tLeave: {"personName": "Ravi Kumar", "type": "Casual leave", "fromDate": "2026-12-01", "toDate": "2026-12-02", "days": 2, "status": "Pending", "reason": "Family function"},
    tCorrection: {"personName": "Ravi Kumar", "date": "2026-11-24", "inTime": "09:00", "outTime": "18:00", "reason": "Forgot to punch", "status": "Pending"},
    tHoliday: {"date": "2026-12-25", "name": "Christmas", "kind": "Public holiday"},
};

Future<void> show(WidgetTester t, Widget w, {Size size = const Size(420, 900)}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  await t.runAsync(() async {
    await t.pumpWidget(MaterialApp(theme: buildTheme(Brightness.light), builder: (c, child) => SkyBackground(child: child!), home: KeyedSubtree(key: UniqueKey(), child: w)));
    for (var i = 0; i < 3; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 300));
      await t.pump(const Duration(milliseconds: 100));
    }
  });
  await t.pump(const Duration(milliseconds: 300));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    final dir = await Directory.systemTemp.createTemp('ji_test');
    await databaseFactory.setDatabasesPath(dir.path);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), (call) async => dir.path);
    final a = AppState.instance;
    a.session = {'mobile': '9000000001', 'name': 'Admin One', 'role': 'admin', 'status': 'approved', 'orgId': 'org1', 'local': true};
    a.org = {'id': 'org1', 'name': 'Grace Org', 'code': 'ABCDEFGH'};
    final u = await Store.save(tUnit, data: {'name': 'Main branch'});
    ids[tUnit] = u.id;
    for (final e in samples.entries) {
      final d = {...e.value};
      if (specs[e.key]!.field('unitId') != null) d['unitId'] = u.id;
      ids[e.key] = (await Store.save(e.key, data: d)).id;
    }
  });

  testWidgets('dashboard on a phone and on a wide window', (t) async {
    await show(t, Scaffold(body: DashboardBody(open: (_) {})));
    expect(find.text('At a Glance'), findsOneWidget);
    await show(t, Scaffold(body: DashboardBody(open: (_) {}, showTools: false)), size: const Size(1280, 800));
    expect(find.text('At a Glance'), findsOneWidget);
  });

  testWidgets('every list, detail and form renders', (t) async {
    for (final spec in specs.values) {
      await show(t, EntityListScreen(spec: spec));
      expect(find.byType(RecordRow), findsWidgets, reason: spec.plural);
      await show(t, EntityDetailScreen(id: ids[spec.type]!, spec: spec));
      expect(find.text(spec.title), findsWidgets, reason: spec.title);
      await show(t, EntityEditScreen(spec: spec, id: ids[spec.type]));
      expect(find.byType(TextFormField), findsWidgets, reason: spec.title);
    }
  });

  testWidgets('alerts and reports', (t) async {
    await show(t, const NotificationsScreen());
    await show(t, const ReportsScreen());
    for (final n in reportNames) {
      final r = await t.runAsync(() => buildReport(n, DateRange(DateTime(2000), DateTime(2100))));
      expect(r!.headers, isNotEmpty, reason: n);
    }
  });

  test('attendance: late and half-day rules, and an approved correction is applied', () async {
    final shift = await Store.save(tShift, data: {'name': 'Day', 'startTime': '09:00', 'endTime': '18:00', 'graceMinutes': 10, 'halfDayHours': 4, 'status': 'Active'});
    final late = await finalizeAttendance({'shiftId': shift.id, 'inTime': '09:30', 'outTime': '18:00', 'status': 'Present'});
    expect(late['status'], 'Late');
    expect(late['hours'], 8.5);
    final ok = await finalizeAttendance({'shiftId': shift.id, 'inTime': '09:05', 'outTime': '18:00', 'status': 'Present'});
    expect(ok['status'], 'Present');
    final half = await finalizeAttendance({'shiftId': shift.id, 'inTime': '09:00', 'outTime': '12:00', 'status': 'Present'});
    expect(half['status'], 'Half day');
    final p = await Store.save(tPerson, data: {'name': 'Zed', 'mobile': '9333333333', 'shiftId': shift.id, 'status': 'Active'});
    await Store.save(tCorrection, data: {'personId': p.id, 'date': '2026-11-20', 'inTime': '09:00', 'outTime': '17:30', 'reason': 'Forgot to punch', 'status': 'Approved', 'mobile': '9333333333'});
    final att = (await Store.list(tAttendance)).where((a) => a.s('personId') == p.id && a.s('date') == '2026-11-20').toList();
    expect(att.length, 1);
    expect(att.first.s('status'), 'Present');
    expect(num_(att.first, 'hours'), 8.5);
  });
}
