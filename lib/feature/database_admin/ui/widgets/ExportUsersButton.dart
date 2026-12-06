import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:optialeader/feature/database_admin/logic/export_users/export_users_cubit.dart';
import 'package:optialeader/feature/database_admin/logic/export_users/export_users_state.dart';

import 'package:easy_localization/easy_localization.dart';

class ExportUsersByRoleButton extends StatelessWidget {
  final String collectionName;
  final String roleField;
  final String fileName;
  final String? buttonTextKey;

  const ExportUsersByRoleButton({
    super.key,
    required this.collectionName,
    this.roleField = 'role',
    this.fileName = 'users_by_role',
    this.buttonTextKey,
  });

  @override
  Widget build(BuildContext context) {
    final labelKey = buttonTextKey ?? 'dashboard.export_by_role_button';

    return BlocProvider(
      create: (_) => ExportUsersCubit(),
      child: BlocConsumer<ExportUsersCubit, ExportUsersState>(
        listener: (context, state) {
          if (state is ExportUsersSuccess) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(state.message.tr())),
            );
          } else if (state is ExportUsersFailure) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text('${'dashboard.export_failed'.tr()}: ${state.error}'),
              ),
            );
          }
        },
        builder: (context, state) {
          final isLoading = state is ExportUsersLoading;

          return ElevatedButton.icon(
            onPressed: isLoading
                ? null
                : () {
                    context.read<ExportUsersCubit>().exportUsersByRole(
                          collectionName: collectionName,
                          roleField: roleField,
                          fileName: fileName,
                        );
                  },
            icon: isLoading
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.table_view),
            label: Text(
              isLoading ? 'dashboard.export_loading'.tr() : labelKey.tr(),
            ),
          );
        },
      ),
    );
  }
}