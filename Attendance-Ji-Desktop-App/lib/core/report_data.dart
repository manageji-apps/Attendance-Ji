import 'db.dart';
import 'store.dart';
import 'util.dart';

class ReportTable {
  final String title;
  final List<String> headers;
  final List<List<String>> rows;
  final List<String> notes;
  ReportTable(this.title, this.headers, this.rows, {this.notes = const []});
}

class DateRange {
  final DateTime from, to; // inclusive
  const DateRange(this.from, this.to);
  bool has(String? s) {
    final d = parseDate(s);
    return d != null && !d.isBefore(from) && !d.isAfter(to);
  }

  String get label => '${fmtDate(dateStr(from))} to ${fmtDate(dateStr(to))}';
}

String _n(num v) => v % 1 == 0 ? '${v.toInt()}' : v.toStringAsFixed(1);
String d(Rec x, String k) => x.s(k).isEmpty ? '' : fmtDate(x.s(k));

/// The reports of the requirements document. Every figure is calculated from the recorded data, not typed in.
const reportNames = ['Daily attendance', 'Monthly attendance sheet', 'Late arrivals', 'Absentees', 'Leave summary', 'Attendance corrections'];

Future<ReportTable> buildReport(String name, DateRange r) async {
  switch (name) {
    case 'Daily attendance':
      final rows = [for (final x in await Store.sorted(tAttendance)) if (r.has(x.s('date'))) [d(x, 'date'), x.s('personName').isEmpty ? x.s('who') : x.s('personName'), x.s('shiftName'), x.s('inTime'), x.s('outTime'), x.s('hours'), x.s('status')]];
      return ReportTable(name, ['Date', 'Person', 'Shift', 'In', 'Out', 'Hours', 'Status'], rows, notes: []);
    case 'Monthly attendance sheet':
      final recs = [for (final x in await Store.list(tAttendance)) if (r.has(x.s('date'))) x];
      final by = <String, List<Rec>>{};
      for (final x in recs) {
        by.putIfAbsent(x.s('personName').isEmpty ? x.s('who') : x.s('personName'), () => []).add(x);
      }
      int c(List<Rec> l, String s) => l.where((x) => x.s('status') == s).length;
      final rows = [for (final e in by.entries) [e.key, '${c(e.value, 'Present')}', '${c(e.value, 'Late')}', '${c(e.value, 'Half day')}', '${c(e.value, 'Absent')}', '${c(e.value, 'On leave')}', _n(e.value.fold<double>(0, (a, x) => a + num_(x, 'hours')))]];
      rows.sort((a, b) => a[0].compareTo(b[0]));
      return ReportTable(name, ['Person', 'Present', 'Late', 'Half day', 'Absent', 'On leave', 'Hours'], rows, notes: [r.label]);
    case 'Late arrivals':
      final rows = [for (final x in await Store.sorted(tAttendance)) if (r.has(x.s('date')) && (x.s('status') == 'Late')) [d(x, 'date'), x.s('personName').isEmpty ? x.s('who') : x.s('personName'), x.s('shiftName'), x.s('inTime')]];
      return ReportTable(name, ['Date', 'Person', 'Shift', 'In'], rows, notes: []);
    case 'Absentees':
      final rows = [for (final x in await Store.sorted(tAttendance)) if (r.has(x.s('date')) && (x.s('status') == 'Absent')) [d(x, 'date'), x.s('personName'), x.s('remarks')]];
      return ReportTable(name, ['Date', 'Person', 'Remarks'], rows, notes: []);
    case 'Leave summary':
      final rows = [for (final x in await Store.sorted(tLeave)) if (r.has(x.s('fromDate'))) [x.s('personName'), x.s('type'), d(x, 'fromDate'), d(x, 'toDate'), x.s('days'), x.s('status')]];
      return ReportTable(name, ['Person', 'Type', 'From', 'To', 'Days', 'Status'], rows, notes: []);
    case 'Attendance corrections':
      final rows = [for (final x in await Store.sorted(tCorrection)) if (r.has(x.s('date'))) [d(x, 'date'), x.s('personName'), x.s('inTime'), x.s('outTime'), x.s('reason'), x.s('status')]];
      return ReportTable(name, ['Date', 'Person', 'In', 'Out', 'Reason', 'Status'], rows, notes: []);
  }
  return ReportTable(name, ['Report'], const [], notes: ['Unknown report']);
}
