import 'package:equatable/equatable.dart';

class BulkImportResult extends Equatable {
  final int doctorsCount;
  final int employeesCount;
  final int judgesCount;

  const BulkImportResult({
    required this.doctorsCount,
    required this.employeesCount,
    required this.judgesCount,
  });

  int get totalCount => doctorsCount + employeesCount + judgesCount;

  @override
  List<Object?> get props => [doctorsCount, employeesCount, judgesCount];
}