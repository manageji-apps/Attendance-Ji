import 'package:flutter/material.dart';

import 'app_state.dart';
import 'db.dart';
import 'perms.dart';
import 'store.dart';
import 'util.dart';
import '../widgets.dart';

// ====================================================================== record types
const tUnit = 'unit'; // branch / department: the scope a person is assigned to
const tShift = 'shift';
const tPerson = 'person';
const tAttendance = 'attendance';
const tLeave = 'leave';
const tCorrection = 'correction';
const tHoliday = 'holiday';
const tAudit = 'audit';
const tSettings = 'settings';
const entityTypes = {tUnit, tShift, tPerson, tAttendance, tLeave, tCorrection, tHoliday, tAudit, tSettings};
/// Types where the newest write simply wins (no conflict dialog).
const lastWriterWinsTypes = {tAudit, tSettings};
/// Types that must reach a new device before the records that refer to them.
const syncFirstTypes = {tUnit, tShift, tPerson};

// ====================================================================== field model
enum FT { text, multiline, number, money, date, time, choice, ref, multiref, flag, phone, email }

class Fld {
  final String key, label;
  final FT t;
  final List<String> opts;
  final String? ref; // record type this field points to
  final bool req;
  final String? hint;
  final String? def;
  const Fld(this.key, this.label, this.t, {this.opts = const [], this.ref, this.req = false, this.hint, this.def});
}

/// A one-tap workflow button on a record (Approve, Resolve, Check out ...): sets fields and saves.
class RecAction {
  final String label;
  final IconData icon;
  final Set<String>? roles; // null = anyone who may edit the record
  final bool Function(Rec) visible;
  final Map<String, dynamic> Function(Rec) apply;
  final String? confirm;
  const RecAction(this.label, this.icon, this.visible, this.apply, {this.roles, this.confirm});
}

/// Records of another type that point to this one (replies of a ticket, movements of an item ...), shown on the detail screen.
class ChildDef {
  final String type, refKey, label;
  const ChildDef(this.type, this.refKey, this.label);
}

typedef SpecBefore = Future<Map<String, dynamic>?> Function(Map<String, dynamic> data, Rec? existing);
typedef SpecAfter = Future<void> Function(Rec rec);

/// 0 = none, 1 = fine (green), 2 = soon (orange), 3 = overdue / expired (light red).
Color? alertTint(int level) => switch (level) { 3 => const Color(0xFFFFDADA), 2 => const Color(0xFFFFE8CC), 1 => const Color(0xFFDDF3E1), _ => null };
Color alertColor(int level) => switch (level) { 3 => const Color(0xFFE5484D), 2 => const Color(0xFFF08A24), _ => const Color(0xFF2EA66B) };

class Spec {
  final String type, title, plural;
  final IconData icon;
  final Color color;
  final List<Fld> fields;
  final String Function(Rec) titleOf;
  final String Function(Rec) subtitleOf;
  final String? statusKey; // field shown as a coloured chip
  final String? numberPrefix; // e.g. 'TKT' -> TKT-2026-001 in field `no`
  final String? dateKey; // used to sort
  final bool descending;
  final int Function(Rec)? alert; // colour coding of a row (see alertTint)
  final List<RecAction> actions;
  final List<ChildDef> children;
  final SpecBefore? beforeSave;
  final SpecAfter? afterSave;
  final int? alertRecent; // the Alerts screen only lists records of the last N days (history types)
  final String? privType; // (not used by the generated apps)
  final List<Fld> privFields;
  const Spec({
    required this.type, required this.title, required this.plural, required this.icon, required this.color, required this.fields,
    required this.titleOf, required this.subtitleOf, this.statusKey, this.numberPrefix, this.dateKey, this.descending = false,
    this.alert, this.actions = const [], this.children = const [], this.beforeSave, this.afterSave, this.alertRecent, this.privType, this.privFields = const [],
  });

  Fld? field(String k) {
    for (final f in [...fields, ...privFields]) {
      if (f.key == k) return f;
    }
    return null;
  }
}

String _s(Rec r, String k) => r.s(k);

/// 1234567.5 -> "12,34,567.50" (Indian digit grouping).
String money(num v) {
  final neg = v < 0;
  final parts = v.abs().toStringAsFixed(2).split('.');
  var i = parts[0];
  if (i.length > 3) {
    final last3 = i.substring(i.length - 3);
    var rest = i.substring(0, i.length - 3);
    final g = <String>[];
    while (rest.length > 2) {
      g.insert(0, rest.substring(rest.length - 2));
      rest = rest.substring(0, rest.length - 2);
    }
    if (rest.isNotEmpty) g.insert(0, rest);
    i = '${g.join(',')},$last3';
  }
  return '${neg ? '-' : ''}$i.${parts[1]}';
}

/// Colour of a status chip.
Color statusColor(String s) {
  const green = {'Active', 'Approved', 'Completed', 'Resolved', 'Closed', 'Done', 'Present', 'Received', 'Valid', 'Delivered', 'Paid', 'Available', 'Verified', 'Passed', 'Fixed'};
  const orange = {'Pending', 'Planned', 'Requested', 'Submitted', 'New', 'Open', 'In progress', 'In Progress', 'On hold', 'On Hold', 'Assigned', 'Waiting', 'Late', 'Half day', 'Draft', 'Scheduled', 'Due soon', 'Low stock'};
  const red = {'Rejected', 'Cancelled', 'Inactive', 'Absent', 'Overdue', 'Expired', 'Breached', 'Urgent', 'Failed', 'Out of stock', 'Suspended'};
  if (green.contains(s)) return const Color(0xFF2E9E5B);
  if (orange.contains(s)) return const Color(0xFFE08A00);
  if (red.contains(s)) return const Color(0xFFD64545);
  return const Color(0xFF3F7FEA);
}

double num_(Rec r, String k) => double.tryParse(r.s(k)) ?? 0;
String _joinNonEmpty(Iterable<String> a, [String sep = ' · ']) => a.where((x) => x.trim().isNotEmpty).join(sep);
int daysTo(String? date) {
  final d = parseDate(date);
  return d == null ? 99999 : d.difference(today()).inDays;
}
/// Light red when the date has passed, orange when it is within [soon] days, green otherwise (0 when there is no date).
int dateAlert(String? date, [int soon = 10]) {
  if (date == null || date.isEmpty) return 0;
  final n = daysTo(date);
  return n < 0 ? 3 : (n <= soon ? 2 : 1);
}

// ====================================================================== choices
const personStatuses = ['Active', 'Inactive'];
const shiftStatuses = ['Active', 'Inactive'];
const attendanceStatuses = ['Present', 'Late', 'Half day', 'Absent', 'On leave', 'Holiday', 'Weekly off'];
const attendanceSources = ['App', 'Manual', 'QR', 'Biometric', 'Correction'];
const leaveTypes = ['Casual leave', 'Sick leave', 'Earned leave', 'Maternity / paternity', 'Loss of pay', 'Other'];
const requestStatuses = ['Pending', 'Approved', 'Rejected', 'Cancelled'];
const holidayKinds = ['Public holiday', 'Company holiday', 'Weekly off'];

final specUnit = Spec(
  type: tUnit, title: 'Branch', plural: 'Branches', icon: Icons.apartment_rounded, color: const Color(0xFF8B6CF0),
  fields: const [
    Fld('name', 'Name', FT.text, req: true),
    Fld('code', 'Code', FT.text),
    Fld('address', 'Address / location', FT.multiline),
    Fld('head', 'Head / in-charge', FT.text),
  ],
  titleOf: (r) => _s(r, 'name'), subtitleOf: (r) => _joinNonEmpty([_s(r, 'code'), _s(r, 'head')]),
);

final specShift = Spec(
  type: tShift, title: 'Shift', plural: 'Shifts & rules', icon: Icons.schedule_rounded, color: const Color(0xFF2F6AE0),
  fields: [
    Fld('name', 'Shift name', FT.text, req: true),
    Fld('startTime', 'Start time', FT.time, req: true),
    Fld('endTime', 'End time', FT.time),
    Fld('graceMinutes', 'Grace time (minutes)', FT.number, def: '10'),
    Fld('halfDayHours', 'Half-day below (hours)', FT.number, def: '4'),
    Fld('weeklyOff', 'Weekly off', FT.text, hint: 'e.g. Sunday'),
    Fld('status', 'Status', FT.choice, opts: shiftStatuses, def: 'Active'),
  ],
  titleOf: (r) => r.s('name'),
  subtitleOf: (r) => _joinNonEmpty([r.s('startTime') + (r.s('endTime').isEmpty ? '' : ' - ' + r.s('endTime')), r.s('graceMinutes').isEmpty ? '' : 'grace ${r.s('graceMinutes')} min']),
  statusKey: 'status',
);

final specPerson = Spec(
  type: tPerson, title: 'Person', plural: 'People', icon: Icons.badge_rounded, color: const Color(0xFF2EA66B),
  fields: [
    Fld('name', 'Name', FT.text, req: true),
    Fld('employeeId', 'Employee ID', FT.text),
    Fld('mobile', 'Mobile (used for check-in)', FT.phone),
    Fld('department', 'Department', FT.text),
    Fld('designation', 'Designation', FT.text),
    Fld('unitId', 'Branch / department', FT.ref, ref: tUnit),
    Fld('shiftId', 'Shift', FT.ref, ref: tShift),
    Fld('joined', 'Joining date', FT.date),
    Fld('status', 'Status', FT.choice, opts: personStatuses, def: 'Active'),
    Fld('notes', 'Notes', FT.multiline),
  ],
  titleOf: (r) => r.s('name'),
  subtitleOf: (r) => _joinNonEmpty([r.s('employeeId'), r.s('department'), r.s('shiftName')]),
  statusKey: 'status',
  beforeSave: personBefore,
  children: [ChildDef(tAttendance, 'personId', 'Attendance'), ChildDef(tLeave, 'personId', 'Leave')],
);

final specAttendance = Spec(
  type: tAttendance, title: 'Attendance', plural: 'Daily attendance', icon: Icons.fingerprint_rounded, color: const Color(0xFF2EA66B),
  fields: [
    Fld('date', 'Date', FT.date, req: true),
    Fld('personId', 'Person', FT.ref, ref: tPerson, req: true),
    Fld('shiftId', 'Shift', FT.ref, ref: tShift),
    Fld('inTime', 'In time', FT.time),
    Fld('outTime', 'Out time', FT.time),
    Fld('hours', 'Hours worked', FT.number, hint: 'Calculated from in and out time'),
    Fld('status', 'Status', FT.choice, opts: attendanceStatuses, def: 'Present'),
    Fld('source', 'Source', FT.choice, opts: attendanceSources, def: 'Manual'),
    Fld('location', 'Location', FT.text),
    Fld('remarks', 'Remarks', FT.multiline),
    Fld('unitId', 'Branch / department', FT.ref, ref: tUnit),
  ],
  titleOf: (r) => _joinNonEmpty([r.s('personName').isEmpty ? r.s('who') : r.s('personName'), fmtDate(r.s('date'))]),
  subtitleOf: (r) => _joinNonEmpty([r.s('status'), r.s('inTime').isEmpty ? '' : 'in ${r.s('inTime')}', r.s('outTime').isEmpty ? '' : 'out ${r.s('outTime')}', r.s('hours').isEmpty ? '' : '${r.s('hours')} h']),
  statusKey: 'status',
  dateKey: 'date',
  descending: true,
  alert: (r) => r.s('status') == 'Absent' ? 3 : (r.s('status') == 'Late' || r.s('status') == 'Half day' ? 2 : (r.s('status').isEmpty ? 0 : 1)),
  beforeSave: attendanceBefore,
  alertRecent: 14,
);

final specLeave = Spec(
  type: tLeave, title: 'Leave request', plural: 'Leave & absence', icon: Icons.beach_access_rounded, color: const Color(0xFFF0668F),
  fields: [
    Fld('personId', 'Person', FT.ref, ref: tPerson, req: true),
    Fld('type', 'Leave type', FT.choice, opts: leaveTypes, req: true, def: 'Casual leave'),
    Fld('fromDate', 'From date', FT.date, req: true),
    Fld('toDate', 'To date', FT.date, req: true),
    Fld('days', 'Days', FT.number, hint: 'Calculated'),
    Fld('reason', 'Reason', FT.multiline),
    Fld('status', 'Status', FT.choice, opts: requestStatuses, def: 'Pending'),
    Fld('decisionNote', 'Decision note', FT.text),
    Fld('unitId', 'Branch / department', FT.ref, ref: tUnit),
  ],
  titleOf: (r) => _joinNonEmpty([r.s('personName'), r.s('type')]),
  subtitleOf: (r) => _joinNonEmpty([fmtDate(r.s('fromDate')) + (r.s('toDate') == r.s('fromDate') ? '' : ' - ' + fmtDate(r.s('toDate'))), r.s('days').isEmpty ? '' : '${r.s('days')} day(s)', r.s('status')]),
  statusKey: 'status',
  dateKey: 'fromDate',
  descending: true,
  alert: (r) => r.s('status') == 'Pending' ? 2 : (r.s('status') == 'Approved' ? 1 : 0),
  beforeSave: leaveBefore,
  actions: [
      RecAction('Approve', Icons.check_circle_outline, (r) => r.s('status') == 'Pending', (r) => {'status': 'Approved'}, roles: {'org_admin', 'hr', 'supervisor'}, ),
      RecAction('Reject', Icons.cancel_outlined, (r) => r.s('status') == 'Pending', (r) => {'status': 'Rejected'}, roles: {'org_admin', 'hr', 'supervisor'}, confirm: 'Reject this leave request?', ),
      RecAction('Cancel request', Icons.undo, (r) => r.s('status') == 'Pending', (r) => {'status': 'Cancelled'}, confirm: 'Cancel this leave request?', ),
    ],
);

final specCorrection = Spec(
  type: tCorrection, title: 'Correction request', plural: 'Corrections', icon: Icons.edit_calendar_rounded, color: const Color(0xFFF08A24),
  fields: [
    Fld('personId', 'Person', FT.ref, ref: tPerson, req: true),
    Fld('date', 'Date', FT.date, req: true),
    Fld('inTime', 'Correct in time', FT.time),
    Fld('outTime', 'Correct out time', FT.time),
    Fld('reason', 'Reason (missed punch ...)', FT.multiline, req: true),
    Fld('status', 'Status', FT.choice, opts: requestStatuses, def: 'Pending'),
    Fld('decisionNote', 'Decision note', FT.text),
    Fld('unitId', 'Branch / department', FT.ref, ref: tUnit),
  ],
  titleOf: (r) => _joinNonEmpty([r.s('personName'), fmtDate(r.s('date'))]),
  subtitleOf: (r) => _joinNonEmpty([r.s('inTime'), r.s('outTime'), r.s('status')], ' · '),
  statusKey: 'status',
  dateKey: 'date',
  descending: true,
  alert: (r) => r.s('status') == 'Pending' ? 2 : (r.s('status') == 'Approved' ? 1 : 0),
  beforeSave: correctionBefore,
  afterSave: correctionAfter,
  actions: [
      RecAction('Approve', Icons.check_circle_outline, (r) => r.s('status') == 'Pending', (r) => {'status': 'Approved'}, roles: {'org_admin', 'hr', 'supervisor'}, ),
      RecAction('Reject', Icons.cancel_outlined, (r) => r.s('status') == 'Pending', (r) => {'status': 'Rejected'}, roles: {'org_admin', 'hr', 'supervisor'}, confirm: 'Reject this correction?', ),
    ],
);

final specHoliday = Spec(
  type: tHoliday, title: 'Holiday', plural: 'Holidays', icon: Icons.celebration_rounded, color: const Color(0xFF8B6CF0),
  fields: [
    Fld('date', 'Date', FT.date, req: true),
    Fld('name', 'Holiday', FT.text, req: true),
    Fld('kind', 'Type', FT.choice, opts: holidayKinds, def: 'Public holiday'),
    Fld('unitId', 'Branch / department (empty = all)', FT.ref, ref: tUnit),
  ],
  titleOf: (r) => r.s('name'),
  subtitleOf: (r) => _joinNonEmpty([fmtDate(r.s('date')), r.s('kind')]),
  dateKey: 'date',
);

final Map<String, Spec> specs = {
  tUnit: specUnit,
  tShift: specShift,
  tPerson: specPerson,
  tAttendance: specAttendance,
  tLeave: specLeave,
  tCorrection: specCorrection,
  tHoliday: specHoliday,
};

/// Choices a person may pick (approvals can only be given by the right roles; the spreadsheet script refuses them from anyone else).
List<String> domainOptions(Spec spec, Fld f, Map<String, dynamic> v) {
  if (spec.type == tLeave && f.key == 'status' && !Perms.hasAny({'org_admin', 'hr', 'supervisor'})) return [for (final o in f.opts) if (o != 'Approved') o];
  if (spec.type == tLeave && f.key == 'status' && !Perms.hasAny({'org_admin', 'hr', 'supervisor'})) return [for (final o in f.opts) if (o != 'Rejected') o];
  if (spec.type == tCorrection && f.key == 'status' && !Perms.hasAny({'org_admin', 'hr', 'supervisor'})) return [for (final o in f.opts) if (o != 'Approved') o];
  if (spec.type == tCorrection && f.key == 'status' && !Perms.hasAny({'org_admin', 'hr', 'supervisor'})) return [for (final o in f.opts) if (o != 'Rejected') o];
  return f.opts;
}

/// Called when a field changes in a form (dependent choices).
void domainOnChange(Spec spec, String key, Map<String, dynamic> v) {
}


// ====================================================================== attendance rules
double _mins(String t) {
  final p = t.split(':');
  return p.length == 2 ? (int.tryParse(p[0]) ?? 0) * 60.0 + (int.tryParse(p[1]) ?? 0) : -1;
}

String hm(DateTime d) => '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

void _say(String m) {
  final c = navKey.currentContext;
  if (c != null) toast(c, m);
}

/// Works out the hours and the status (Late / Half day) of an attendance record from its in / out time and the person's shift.
Future<Map<String, dynamic>> finalizeAttendance(Map<String, dynamic> data) async {
  final out = {...data};
  final i = _mins('${out['inTime'] ?? ''}'), o = _mins('${out['outTime'] ?? ''}');
  if (i >= 0 && o >= i) out['hours'] = double.parse(((o - i) / 60).toStringAsFixed(2));
  if (i < 0 || o < i) out.remove('hours');
  final shiftId = '${out['shiftId'] ?? ''}';
  final shift = shiftId.isEmpty ? null : await Store.get(shiftId);
  final st = '${out['status'] ?? ''}';
  if (shift != null && (st.isEmpty || st == 'Present' || st == 'Late' || st == 'Half day') && i >= 0) {
    final start = _mins(shift.s('startTime'));
    final grace = double.tryParse(shift.s('graceMinutes')) ?? 0;
    final half = double.tryParse(shift.s('halfDayHours')) ?? 0;
    var s = 'Present';
    if (start >= 0 && i > start + grace) s = 'Late';
    if (out['hours'] != null && half > 0 && (out['hours'] as double) < half) s = 'Half day';
    out['status'] = s;
  }
  return out;
}

Future<Map<String, dynamic>?> attendanceBefore(Map<String, dynamic> data, Rec? existing) async {
  final pid = '${data['personId'] ?? ''}';
  final person = pid.isEmpty ? null : await Store.get(pid);
  if (person != null) {
    data['mobile'] = person.s('mobile');
    if ('${data['unitId'] ?? ''}'.isEmpty) data['unitId'] = person.s('unitId');
    if ('${data['shiftId'] ?? ''}'.isEmpty) data['shiftId'] = person.s('shiftId');
  }
  if (existing != null && existing.s('who').isNotEmpty) data['who'] = existing.s('who');
  if (existing == null && person != null) {
    final dup = (await Store.list(tAttendance)).where((x) => x.s('personId') == person.id && x.s('date') == '${data['date']}');
    if (dup.isNotEmpty) {
      _say('Attendance of ${person.s('name')} for this day is already recorded. Edit that record instead.');
      return null;
    }
  }
  final i = _mins('${data['inTime'] ?? ''}'), o = _mins('${data['outTime'] ?? ''}');
  if (i >= 0 && o >= 0 && o < i) {
    _say('The out time is before the in time.');
    return null;
  }
  return finalizeAttendance(data);
}

Future<Map<String, dynamic>?> personBefore(Map<String, dynamic> data, Rec? existing) async {
  data['mobile'] = normMobile('${data['mobile'] ?? ''}');
  return data;
}

Future<Map<String, dynamic>?> leaveBefore(Map<String, dynamic> data, Rec? existing) async {
  final from = parseDate('${data['fromDate'] ?? ''}'), to = parseDate('${data['toDate'] ?? ''}');
  if (from != null && to != null) {
    if (to.isBefore(from)) {
      _say('The "To date" cannot be before the "From date".');
      return null;
    }
    data['days'] = to.difference(from).inDays + 1;
  }
  final pid = '${data['personId'] ?? ''}';
  final person = pid.isEmpty ? null : await Store.get(pid);
  if (person != null) {
    data['mobile'] = person.s('mobile');
    if ('${data['unitId'] ?? ''}'.isEmpty) data['unitId'] = person.s('unitId');
  }
  return data;
}

Future<Map<String, dynamic>?> correctionBefore(Map<String, dynamic> data, Rec? existing) async {
  final pid = '${data['personId'] ?? ''}';
  final person = pid.isEmpty ? null : await Store.get(pid);
  if (person != null) {
    data['mobile'] = person.s('mobile');
    if ('${data['unitId'] ?? ''}'.isEmpty) data['unitId'] = person.s('unitId');
  }
  return data;
}

/// An approved correction is written into the person's attendance of that day (once).
Future<void> correctionAfter(Rec c) async {
  if (c.s('status') != 'Approved' || c.data['applied'] == true) return;
  final pid = c.s('personId');
  if (pid.isEmpty) return;
  final person = await Store.get(pid);
  final day = (await Store.list(tAttendance)).where((x) => x.s('personId') == pid && x.s('date') == c.s('date')).firstOrNull;
  final base = {
    ...?day?.data,
    'date': c.s('date'), 'personId': pid, 'mobile': c.s('mobile'), 'unitId': c.s('unitId').isNotEmpty ? c.s('unitId') : (person?.s('unitId') ?? ''),
    'shiftId': day?.s('shiftId').isNotEmpty == true ? day!.s('shiftId') : (person?.s('shiftId') ?? ''),
    'inTime': c.s('inTime').isNotEmpty ? c.s('inTime') : (day?.s('inTime') ?? ''),
    'outTime': c.s('outTime').isNotEmpty ? c.s('outTime') : (day?.s('outTime') ?? ''),
    'status': 'Present', 'source': 'Correction',
  };
  final data = await finalizeAttendance(base);
  await Store.save(tAttendance, id: day?.id, data: data, summary: 'Attendance corrected: ${person?.s('name') ?? ''} ${c.s('date')}');
  await Store.save(tCorrection, id: c.id, data: {...c.data, 'applied': true}, audit: false);
}
