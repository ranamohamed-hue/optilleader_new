import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:optialeader/core/services/export_users_to_excel.dart';
import 'export_users_state.dart';

class ExportUsersCubit extends Cubit<ExportUsersState> {
  ExportUsersCubit() : super(ExportUsersInitial());

  Future<void> exportUsersByRole({
    required String collectionName,
    String roleField = 'role',
    String fileName = 'users_by_role',
  }) async {
    emit(ExportUsersLoading());
    try {
      await ExportUsersByRoleToExcel.exportGroupedByRole(
        collectionName: collectionName,
        roleField: roleField,
        fileName: fileName,
      );
      emit(const ExportUsersSuccess(message: 'dashboard.export_success'));
    } catch (e) {
      emit(ExportUsersFailure(e.toString()));
    }
  }
}