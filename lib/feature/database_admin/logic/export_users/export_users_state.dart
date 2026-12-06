import 'package:equatable/equatable.dart';

abstract class ExportUsersState extends Equatable {
  const ExportUsersState();

  @override
  List<Object?> get props => [];
}

class ExportUsersInitial extends ExportUsersState {}

class ExportUsersLoading extends ExportUsersState {}

class ExportUsersSuccess extends ExportUsersState {
  final String message;

  const ExportUsersSuccess({this.message = 'تم تصدير الملف بنجاح'});

  @override
  List<Object?> get props => [message];
}

class ExportUsersFailure extends ExportUsersState {
  final String error;

  const ExportUsersFailure(this.error);

  @override
  List<Object?> get props => [error];
}