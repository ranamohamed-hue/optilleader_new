import 'dart:convert';
import 'dart:io';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

typedef UserRow = Map<String, String>;

class ExportUsersByRoleToExcel {
  // أي حقل ID خاص بـ Firebase مستبعد تماماً من هنا
  static const Set<String> _forbiddenFirebaseIds = {
    'doc_id',
    'uid',
    'user_id',
    'userId',
    'id',
  };

  static Future<void> exportGroupedByRole({
    required String collectionName,
    String roleField = 'role',
    String fileName = 'users_by_role',
  }) async {
    final snapshot = await FirebaseFirestore.instance
        .collection(collectionName)
        .get();

    if (snapshot.docs.isEmpty) {
      throw Exception('لا توجد بيانات للتصدير');
    }

    final List<UserRow> cleanRows = [];

    for (final doc in snapshot.docs) {
      final rawData = Map<String, dynamic>.from(doc.data());

      // حذف أي معرفات Firebase احتياطياً حتى لا تتسرب أبداً
      for (final forbiddenKey in _forbiddenFirebaseIds) {
        rawData.remove(forbiddenKey);
      }

      final rawRole = rawData[roleField]?.toString().trim();
      final roleGroup =
          (rawRole == null || rawRole.isEmpty) ? 'غير محدد' : rawRole;

      final profileMap = rawData['profile'] is Map
          ? Map<String, dynamic>.from(rawData['profile'] as Map)
          : <String, dynamic>{};

      final parsedDisplayName = _extractLangMap(profileMap['display_name']);
      final parsedFaculty = _extractLangMap(
        rawData['faculty'] ?? profileMap['faculty'],
      );
      final parsedUniversity = _extractLangMap(
        rawData['university'] ?? profileMap['university'],
      );

      final nameAr = _firstNonEmpty([
        rawData['nameAr']?.toString(),
        parsedDisplayName['ar'],
      ]);
      final nameEn = _firstNonEmpty([
        rawData['nameEn']?.toString(),
        parsedDisplayName['en'],
      ]);

      final facultyAr = _firstNonEmpty([
        rawData['faculty_ar']?.toString(),
        profileMap['faculty_ar']?.toString(),
        parsedFaculty['ar'],
      ]);
      final facultyEn = _firstNonEmpty([
        rawData['faculty_en']?.toString(),
        profileMap['faculty_en']?.toString(),
        parsedFaculty['en'],
      ]);

      final universityAr = _firstNonEmpty([
        rawData['university_ar']?.toString(),
        profileMap['university_ar']?.toString(),
        parsedUniversity['ar'],
      ]);
      final universityEn = _firstNonEmpty([
        rawData['university_en']?.toString(),
        profileMap['university_en']?.toString(),
        parsedUniversity['en'],
      ]);

      final parsedPhone =
          _extractPhone(rawData['phone'] ?? profileMap['phone']);

      cleanRows.add({
        'role_group': roleGroup,
        'employee_id':
            _formatValue(rawData['employee_id'] ?? profileMap['employee_id']),
        'name_ar': nameAr,
        'name_en': nameEn,
        'university_email': _formatValue(rawData['university_email']),
        'national_id':
            _formatValue(rawData['national_id'] ?? profileMap['national_id']),
        'phone': parsedPhone,
        'faculty_ar': facultyAr,
        'faculty_en': facultyEn,
        'university_ar': universityAr,
        'university_en': universityEn,
        'is_active': _formatValue(rawData['is_active']),
        'is_first_login': _formatValue(rawData['isFirstLogin']),
      });
    }

    // ترتيب حسب الدور لتسهيل الفرز والفلترة داخل Excel / Sheets
    cleanRows.sort((a, b) =>
        '${a['role_group']}'.compareTo('${b['role_group']}'));

    const List<String> headers = [
      'role_group',
      'employee_id',
      'name_ar',
      'name_en',
      'university_email',
      'national_id',
      'phone',
      'faculty_ar',
      'faculty_en',
      'university_ar',
      'university_en',
      'is_active',
      'is_first_login',
    ];

    final StringBuffer csvBuffer = StringBuffer('\uFEFF');
    csvBuffer.writeln('sep=,');
    csvBuffer.writeln(headers.map(_escapeCsv).join(','));

    for (final row in cleanRows) {
      final line = headers.map((h) => _escapeCsv(row[h] ?? '')).join(',');
      csvBuffer.writeln(line);
    }

    final dir = await getTemporaryDirectory();
    final filePath =
        '${dir.path}/${fileName}_${DateTime.now().millisecondsSinceEpoch}.csv';
    final file = File(filePath);
    await file.writeAsBytes(
      utf8.encode(csvBuffer.toString()),
      flush: true,
    );

    await Share.shareXFiles(
      [XFile(filePath)],
      text: 'ملف بيانات المستخدمين منظّم حسب الدور (بدون معرفات Firebase)',
    );
  }

  static Map<String, String> _extractLangMap(dynamic raw) {
    if (raw is Map) {
      return {
        'ar': _formatValue(raw['ar']),
        'en': _formatValue(raw['en']),
      };
    }
    final text = _formatValue(raw);
    if (text.isEmpty) return {'ar': '', 'en': ''};

    String ar = '';
    String en = '';
    for (final part in text.split('|')) {
      final trimmed = part.trim();
      if (trimmed.startsWith('ar:')) {
        ar = trimmed.replaceFirst('ar:', '').trim();
      } else if (trimmed.startsWith('en:')) {
        en = trimmed.replaceFirst('en:', '').trim();
      }
    }
    if (ar.isEmpty && en.isEmpty) {
      return {'ar': text, 'en': ''};
    }
    return {'ar': ar, 'en': en};
  }

  static String _extractPhone(dynamic raw) {
    if (raw is Map) {
      return _firstNonEmpty([
        raw['phone1']?.toString(),
        raw['phone']?.toString(),
        _formatValue(raw),
      ]);
    }
    final text = _formatValue(raw);
    if (text.startsWith('phone1:')) {
      return text.replaceFirst('phone1:', '').trim();
    }
    return text;
  }

  static String _firstNonEmpty(List<String?> values) {
    for (final v in values) {
      if (v != null && v.trim().isNotEmpty) {
        return v.trim();
      }
    }
    return '';
  }

  static String _escapeCsv(dynamic value) {
    final text = '${value ?? ''}'
        .replaceAll('\r\n', ' ')
        .replaceAll('\n', ' ')
        .replaceAll('"', '""')
        .trim();
    return '"$text"';
  }

  static String _formatValue(dynamic value) {
    if (value == null) return '';
    if (value is Timestamp) {
      final dt = value.toDate().toLocal();
      final mm = dt.month.toString().padLeft(2, '0');
      final dd = dt.day.toString().padLeft(2, '0');
      return '${dt.year}-$mm-$dd';
    }
    if (value is List) {
      return value
          .map((e) => _formatValue(e))
          .where((s) => s.isNotEmpty)
          .join('، ');
    }
    if (value is Map) {
      return value.entries
          .map((e) => '${e.key}: ${_formatValue(e.value)}')
          .join(' | ');
    }
    return value.toString();
  }
}