import 'package:flutter_bloc/flutter_bloc.dart';
import 'bulk_import_state.dart';
import 'package:optialeader/feature/database_admin/data/repo/bulk_import_repository.dart';

class BulkImportCubit extends Cubit<BulkImportState> {
  final BulkImportRepository _repository;

  BulkImportCubit(this._repository) : super(BulkImportInitial());

  Future<void> importExcel() async {
    emit(BulkImportLoading());
    final res = await _repository.pickAndImportUsersExcel();
    res.fold(
      (err) => emit(BulkImportFailure(err)),
      (result) => emit(BulkImportSuccess(result)),
    );
  }
}