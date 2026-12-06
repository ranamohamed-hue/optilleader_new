import 'dart:typed_data';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:dartz/dartz.dart';
import 'package:file_picker/file_picker.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:spreadsheet_decoder/spreadsheet_decoder.dart';
import 'package:optialeader/firebase_options.dart';
import 'package:optialeader/feature/database_admin/data/models/bulk_import_result.dart';

class _ResolvedAuthUser {
  final String uid;
  final bool isNewUser;

  const _ResolvedAuthUser({
    required this.uid,
    required this.isNewUser,
  });
}

class BulkImportRepository {
  final FirebaseFirestore _firestore;

  BulkImportRepository({FirebaseFirestore? firestore})
      : _firestore = firestore ?? FirebaseFirestore.instance;

  Future<Either<String, BulkImportResult>> pickAndImportUsersExcel() async {
    try {
      final picked = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['xlsx'],
        withData: true,
      );

      if (picked == null || picked.files.isEmpty) {
        return const Left('لم يتم اختيار أي ملف');
      }

      final bytes = picked.files.first.bytes;
      if (bytes == null || bytes.isEmpty) {
        return const Left('تعذر قراءة بيانات الملف المختار');
      }

      return await _importFromBytes(bytes);
    } catch (e) {
      return Left('حدث خطأ أثناء اختيار أو استيراد الملف: $e');
    }
  }

  Future<Either<String, BulkImportResult>> _importFromBytes(
    Uint8List fileBytes,
  ) async {
    FirebaseApp? tempApp;
    try {
      final decoder = SpreadsheetDecoder.decodeBytes(fileBytes, update: false);
      if (decoder.tables.isEmpty) {
        return const Left('ملف الإكسل فارغ أو غير صالح');
      }

      tempApp = await Firebase.initializeApp(
        name: 'bulk_import_temp_${DateTime.now().millisecondsSinceEpoch}',
        options: DefaultFirebaseOptions.currentPlatform,
      );
      final tempAuth = FirebaseAuth.instanceFor(app: tempApp);
      final usersCol = _firestore.collection('users');

      Future<_ResolvedAuthUser> resolveOrCreateAuthUser({
        required String email,
        required String nationalId,
      }) async {
        final cleanEmail = email.trim().toLowerCase();
        final cleanId = nationalId.trim();

        if (cleanEmail.isEmpty) {
          throw Exception('البريد الجامعي مطلوب لبعض السجلات');
        }
        if (cleanId.isEmpty) {
          throw Exception('الرقم القومي مطلوب للمستخدم: $cleanEmail');
        }
        if (cleanId.length < 6) {
          throw Exception(
            'الرقم القومي يجب أن يكون 6 أحرف أو أرقام على الأقل للمستخدم: $cleanEmail',
          );
        }

        try {
          final cred = await tempAuth.createUserWithEmailAndPassword(
            email: cleanEmail,
            password: cleanId,
          );
          await tempAuth.signOut();
          final uid = cred.user?.uid;
          if (uid == null || uid.isEmpty) {
            throw Exception('تعذر الحصول على UID للمستخدم: $cleanEmail');
          }
          return _ResolvedAuthUser(uid: uid, isNewUser: true);
        } on FirebaseAuthException catch (e) {
          if (e.code == 'email-already-in-use') {
            // 1) نبحث عن uid موجود في Firestore بنفس البريد الجامعي
            final existingSnap = await usersCol
                .where('university_email', isEqualTo: cleanEmail)
                .limit(1)
                .get();

            if (existingSnap.docs.isNotEmpty) {
              final doc = existingSnap.docs.first;
              final docUid = (doc.data()['uid'] ?? doc.id).toString().trim();
              if (docUid.isNotEmpty) {
                return _ResolvedAuthUser(uid: docUid, isNewUser: false);
              }
            }

            // 2) لو مش موجود في Firestore، نحاول الدخول بالباسورد المبدئية لأخذ الـ uid
            try {
              final signInCred = await tempAuth.signInWithEmailAndPassword(
                email: cleanEmail,
                password: cleanId,
              );
              final signedUid = signInCred.user?.uid;
              await tempAuth.signOut();
              if (signedUid != null && signedUid.isNotEmpty) {
                return _ResolvedAuthUser(uid: signedUid, isNewUser: false);
              }
            } catch (_) {
              await tempAuth.signOut();
            }

            throw Exception(
              'البريد الجامعي مسجل مسبقاً في المصادقة وتعذر تحديد UID الخاص به: $cleanEmail',
            );
          }

          throw Exception(
            'فشل إنشاء حساب المصادقة لـ $cleanEmail: ${e.message ?? e.code}',
          );
        }
      }

      WriteBatch batch = _firestore.batch();
      int opsInBatch = 0;

      Future<void> addToBatch(
        DocumentReference docRef,
        Map<String, dynamic> data,
      ) async {
        batch.set(docRef, data, SetOptions(merge: true));
        opsInBatch++;
        if (opsInBatch >= 450) {
          await batch.commit();
          batch = _firestore.batch();
          opsInBatch = 0;
        }
      }

      int colIndex(List<String> headers, String key) =>
          headers.indexOf(key.toLowerCase());

      String formatRawValue(dynamic raw) {
        if (raw == null) return '';
        if (raw is double) {
          if (raw == raw.truncateToDouble()) return raw.toInt().toString();
        }
        return raw.toString().trim();
      }

      String cellText(List<dynamic> row, List<String> headers, String key) {
        final idx = colIndex(headers, key);
        if (idx < 0 || idx >= row.length) return '';
        return formatRawValue(row[idx]);
      }

      DateTime? parseDate(String raw) {
        if (raw.isEmpty) return null;
        return DateTime.tryParse(raw.replaceAll('/', '-').trim());
      }

      Timestamp? toTimestamp(DateTime? dt) =>
          dt != null ? Timestamp.fromDate(dt) : null;

      bool parseBool(String raw, {required bool defaultValue}) {
        if (raw.isEmpty) return defaultValue;
        final v = raw.toLowerCase().trim();
        if (v == 'true' || v == '1' || v == 'نعم' || v == 'yes') return true;
        if (v == 'false' || v == '0' || v == 'لا' || v == 'no') return false;
        return defaultValue;
      }

      int parseInt(String raw, {int defaultValue = 0}) {
        return int.tryParse(raw.trim()) ?? defaultValue;
      }

      Future<bool> resolveIsFirstLogin({
        required DocumentReference docRef,
        required bool isNewUser,
      }) async {
        if (isNewUser) return true;
        final snap = await docRef.get();
        if (!snap.exists) return true;
        final existingData = snap.data() as Map<String, dynamic>?;
        final existingFlag = existingData?['isFirstLogin'];
        return existingFlag is bool ? existingFlag : true;
      }

      Future<Timestamp> resolveCreatedAt({
        required DocumentReference docRef,
        required DateTime now,
      }) async {
        final snap = await docRef.get();
        if (snap.exists) {
          final existingData = snap.data() as Map<String, dynamic>?;
          final existingCreatedAt = existingData?['created_at'];
          if (existingCreatedAt is Timestamp) {
            return existingCreatedAt;
          }
        }
        return Timestamp.fromDate(now);
      }

      final now = DateTime.now();
      int doctorsCount = 0;
      int employeesCount = 0;
      int judgesCount = 0;

      // 1) شيت الدكاترة: doctors
      final doctorsTable = decoder.tables['doctors'];
      if (doctorsTable != null && doctorsTable.rows.length > 1) {
        final headers = doctorsTable.rows.first
            .map((c) => formatRawValue(c).toLowerCase())
            .toList();

        for (var i = 1; i < doctorsTable.rows.length; i++) {
          final row = doctorsTable.rows[i];
          final email = cellText(row, headers, 'university_email').toLowerCase();
          if (email.isEmpty) continue;

          final nationalId = cellText(row, headers, 'national_id');
          final resolved = await resolveOrCreateAuthUser(
            email: email,
            nationalId: nationalId,
          );
          final authUid = resolved.uid;
          final docRef = usersCol.doc(authUid);

          final isFirstLogin = await resolveIsFirstLogin(
            docRef: docRef,
            isNewUser: resolved.isNewUser,
          );
          final createdAt = await resolveCreatedAt(
            docRef: docRef,
            now: now,
          );

          final isActive =
              parseBool(cellText(row, headers, 'is_active'), defaultValue: true);
          final isOnVacation = parseBool(
            cellText(row, headers, 'is_on_vacation'),
            defaultValue: false,
          );
          final hasPermanentPosition = parseBool(
            cellText(row, headers, 'has_permanent_position'),
            defaultValue: true,
          );
          final disciplinaryClearance = parseBool(
            cellText(row, headers, 'disciplinary_clearance'),
            defaultValue: true,
          );

          await addToBatch(docRef, {
            'uid': authUid,
            'role': 'doctor',
            'isFirstLogin': isFirstLogin,
            'university_email': email,
            'alternative_email': cellText(row, headers, 'alternative_email'),
            'national_id': nationalId,
            'employee_id': cellText(row, headers, 'employee_id'),
            'is_active': isActive,
            'job_history': [],
            'digital_archive': [],
            'profile': {
              'display_name': {
                'ar': cellText(row, headers, 'name_ar'),
                'en': cellText(row, headers, 'name_en'),
              },
              'phone': {'phone1': cellText(row, headers, 'phone')},
              'address': {
                'ar': cellText(row, headers, 'address_ar'),
                'en': cellText(row, headers, 'address_en'),
              },
              'profile_image': '',
              'nationality_ar': cellText(row, headers, 'nationality_ar'),
              'nationality_en': cellText(row, headers, 'nationality_en'),
              'current_job_ar': cellText(row, headers, 'current_job_ar'),
              'current_job_en': cellText(row, headers, 'current_job_en'),
              'social_status_ar': cellText(row, headers, 'social_status_ar'),
              'social_status_en': cellText(row, headers, 'social_status_en'),
              'birth_date':
                  toTimestamp(parseDate(cellText(row, headers, 'birth_date'))),
              'university_ar': cellText(row, headers, 'university_ar'),
              'university_en': cellText(row, headers, 'university_en'),
              'faculty_ar': cellText(row, headers, 'faculty_ar'),
              'faculty_en': cellText(row, headers, 'faculty_en'),
              'department_ar': cellText(row, headers, 'department_ar'),
              'department_en': cellText(row, headers, 'department_en'),
              'hiring_date':
                  toTimestamp(parseDate(cellText(row, headers, 'hiring_date'))),
            },
            'academic_profile': {
              'history': [],
              'cv_url': '',
              'professor_rank_date': toTimestamp(
                parseDate(cellText(row, headers, 'professor_rank_date')),
              ),
              'active_duty_since_date': toTimestamp(
                parseDate(cellText(row, headers, 'active_duty_since_date')),
              ),
            },
            'eligibility_data': {
              'is_on_vacation': isOnVacation,
              'has_permanent_position': hasPermanentPosition,
              'disciplinary_clearance': disciplinaryClearance,
              'is_active': isActive,
              'is_on_secondment': false,
              'is_on_unpaid_leave': false,
            },
            'leadership_data': {
              'previous_roles': <String>[],
              'internal_committees': <String>[],
              'work_plan_file_url': null,
              'work_plan_status': null,
            },
            'security_data': {
              'has_criminal_record': false,
              'holds_party_position': false,
            },
            'scientific_work': {
              'research_papers': [],
              'conferences': [],
              'exhibitions': [],
              'courses': [],
              'academic_activities': null,
            },
            'admin_proofs': {
              'has_health_certificate': false,
              'has_committee_membership': false,
              'has_self_evaluation_report': false,
              'has_arbitration_plan': false,
              'has_admin_experience': false,
              'has_excellent_performance_reports': false,
              'is_top3_senior': false,
              'has_supreme_council_training': false,
              'has_fldc_training': false,
              'years_as_dean': null,
            },
            'created_at': createdAt,
            'updated_at': Timestamp.fromDate(now),
          });
          doctorsCount++;
        }
      }

      // 2) شيت الموظفين: employees
      final employeesTable = decoder.tables['employees'];
      if (employeesTable != null && employeesTable.rows.length > 1) {
        final headers = employeesTable.rows.first
            .map((c) => formatRawValue(c).toLowerCase())
            .toList();

        for (var i = 1; i < employeesTable.rows.length; i++) {
          final row = employeesTable.rows[i];
          final email = cellText(row, headers, 'university_email').toLowerCase();
          if (email.isEmpty) continue;

          final nationalId = cellText(row, headers, 'national_id');
          final resolved = await resolveOrCreateAuthUser(
            email: email,
            nationalId: nationalId,
          );
          final authUid = resolved.uid;
          final docRef = usersCol.doc(authUid);

          final isFirstLogin = await resolveIsFirstLogin(
            docRef: docRef,
            isNewUser: resolved.isNewUser,
          );
          final createdAt = await resolveCreatedAt(
            docRef: docRef,
            now: now,
          );

          final isActive =
              parseBool(cellText(row, headers, 'is_active'), defaultValue: true);
          final isOnVacation = parseBool(
            cellText(row, headers, 'is_on_vacation'),
            defaultValue: false,
          );

          await addToBatch(docRef, {
            'uid': authUid,
            'role': 'admin_manager',
            'isFirstLogin': isFirstLogin,
            'university_email': email,
            'national_id': nationalId,
            'employee_id': cellText(row, headers, 'employee_id'),
            'is_active': isActive,
            'profile': {
              'display_name': {
                'ar': cellText(row, headers, 'name_ar'),
                'en': cellText(row, headers, 'name_en'),
              },
              'phone': {'phone1': cellText(row, headers, 'phone')},
              'profile_image': '',
              'nationality_ar': cellText(row, headers, 'nationality_ar'),
              'nationality_en': cellText(row, headers, 'nationality_en'),
              'birth_date':
                  toTimestamp(parseDate(cellText(row, headers, 'birth_date'))),
              'university_ar': cellText(row, headers, 'university_ar'),
              'university_en': cellText(row, headers, 'university_en'),
              'faculty_ar': cellText(row, headers, 'faculty_ar'),
              'faculty_en': cellText(row, headers, 'faculty_en'),
              'department_ar': cellText(row, headers, 'department_ar'),
              'department_en': cellText(row, headers, 'department_en'),
            },
            'job_info': {
              'current_job_ar': cellText(row, headers, 'current_job_ar'),
              'current_job_en': cellText(row, headers, 'current_job_en'),
              'degree': cellText(row, headers, 'degree'),
              'graduation_year': cellText(row, headers, 'graduation_year'),
              'years_of_admin_experience': parseInt(
                cellText(row, headers, 'years_of_admin_experience'),
              ),
              'admin_sector_name': cellText(row, headers, 'admin_sector_name'),
              'admin_sub_dept_name':
                  cellText(row, headers, 'admin_sub_dept_name'),
            },
            'eligibility_data': {
              'is_on_vacation': isOnVacation,
              'has_permanent_position': true,
              'disciplinary_clearance': true,
              'is_active': isActive,
            },
            'created_at': createdAt,
            'updated_at': Timestamp.fromDate(now),
          });
          employeesCount++;
        }
      }

      // 3) شيت المحكمين: judges
      final judgesTable = decoder.tables['judges'];
      if (judgesTable != null && judgesTable.rows.length > 1) {
        final headers = judgesTable.rows.first
            .map((c) => formatRawValue(c).toLowerCase())
            .toList();

        for (var i = 1; i < judgesTable.rows.length; i++) {
          final row = judgesTable.rows[i];
          final email = cellText(row, headers, 'university_email').toLowerCase();
          if (email.isEmpty) continue;

          final nationalId = cellText(row, headers, 'national_id');
          final resolved = await resolveOrCreateAuthUser(
            email: email,
            nationalId: nationalId,
          );
          final authUid = resolved.uid;
          final docRef = usersCol.doc(authUid);

          final isFirstLogin = await resolveIsFirstLogin(
            docRef: docRef,
            isNewUser: resolved.isNewUser,
          );
          final createdAt = await resolveCreatedAt(
            docRef: docRef,
            now: now,
          );

          final isActive =
              parseBool(cellText(row, headers, 'is_active'), defaultValue: true);

          await addToBatch(docRef, {
            'uid': authUid,
            'role': 'judge',
            'isFirstLogin': isFirstLogin,
            'university_email': email,
            'national_id': nationalId,
            'employee_id': cellText(row, headers, 'employee_id'),
            'is_active': isActive,
            'profile': {
              'display_name': {
                'ar': cellText(row, headers, 'name_ar'),
                'en': cellText(row, headers, 'name_en'),
              },
              'phone': {'phone1': cellText(row, headers, 'phone')},
              'university_ar': cellText(row, headers, 'university_ar'),
              'university_en': cellText(row, headers, 'university_en'),
              'faculty_ar': cellText(row, headers, 'faculty_ar'),
              'faculty_en': cellText(row, headers, 'faculty_en'),
              'department_ar': cellText(row, headers, 'department_ar'),
              'department_en': cellText(row, headers, 'department_en'),
              'profile_image': '',
            },
            'eligibility_data': {
              'is_active': isActive,
              'is_on_vacation': false,
            },
            'created_at': createdAt,
            'updated_at': Timestamp.fromDate(now),
          });
          judgesCount++;
        }
      }

      if (opsInBatch > 0) {
        await batch.commit();
      }

      return Right(
        BulkImportResult(
          doctorsCount: doctorsCount,
          employeesCount: employeesCount,
          judgesCount: judgesCount,
        ),
      );
    } catch (e) {
      return Left('فشل استيراد ملف الإكسل: $e');
    } finally {
      if (tempApp != null) {
        await tempApp.delete();
      }
    }
  }
}