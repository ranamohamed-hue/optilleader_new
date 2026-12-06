import 'package:equatable/equatable.dart';
import '../../data/models/bulk_import_result.dart';

abstract class BulkImportState extends Equatable {
  const BulkImportState();

  @override
  List<Object?> get props => [];
}

class BulkImportInitial extends BulkImportState {}

class BulkImportLoading extends BulkImportState {}

class BulkImportSuccess extends BulkImportState {
  final BulkImportResult result;

  const BulkImportSuccess(this.result);

  @override
  List<Object?> get props => [result];
}

class BulkImportFailure extends BulkImportState {
  final String message;

  const BulkImportFailure(this.message);

  @override
  List<Object?> get props => [message];
}