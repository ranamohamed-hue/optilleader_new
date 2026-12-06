import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:optialeader/feature/database_admin/data/repo/bulk_import_repository.dart';
import 'package:optialeader/feature/database_admin/logic/bulk_import/bulk_import_cubit.dart';
import 'package:optialeader/feature/database_admin/logic/bulk_import/bulk_import_state.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
class BulkImportActionCard extends StatelessWidget {
  final VoidCallback? onImportSuccess;

  const BulkImportActionCard({
    super.key,
    this.onImportSuccess,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return BlocProvider(
      create: (_) => BulkImportCubit(BulkImportRepository()),
      child: BlocConsumer<BulkImportCubit, BulkImportState>(
        listener: (context, state) {
          if (state is BulkImportSuccess) {
            final r = state.result;
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  'dashboard.import_success_summary'.tr(
                    namedArgs: {
                      'total': r.totalCount.toString(),
                      'doctors': r.doctorsCount.toString(),
                      'employees': r.employeesCount.toString(),
                      'judges': r.judgesCount.toString(),
                    },
                  ),
                  style: const TextStyle(fontFamily: 'Cairo'),
                ),
              ),
            );
            onImportSuccess?.call();
          } else if (state is BulkImportFailure) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  state.message,
                  style: const TextStyle(fontFamily: 'Cairo'),
                ),
              ),
            );
          }
        },
        builder: (context, state) {
          final isLoading = state is BulkImportLoading;

          return GestureDetector(
            onTap: isLoading
                ? null
                : () => context.read<BulkImportCubit>().importExcel(),
            child: Container(
              margin: EdgeInsets.only(bottom: 15.h),
              padding: EdgeInsets.all(18.w),
              decoration: BoxDecoration(
                color: Colors.indigo,
                borderRadius: BorderRadius.circular(15.r),
                boxShadow: const [
                  BoxShadow(
                    color: Colors.black12,
                    blurRadius: 6,
                    offset: Offset(0, 3),
                  ),
                ],
              ),
              child: Row(
                children: [
                  isLoading
                      ? SizedBox(
                          width: 24.sp,
                          height: 24.sp,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.5,
                            color: theme.colorScheme.secondary,
                          ),
                        )
                      : Icon(
                          Icons.upload_file,
                          color: theme.colorScheme.secondary,
                          size: 26.sp,
                        ),
                  SizedBox(width: 15.w),
                  Expanded(
                    child: Text(
                      isLoading
                          ? 'dashboard.importing_excel'.tr()
                          : 'dashboard.import_excel'.tr(),
                      style: theme.textTheme.bodyLarge?.copyWith(
                        color: Colors.white,
                        fontWeight: FontWeight.w600,
                        fontFamily: 'Cairo',
                      ),
                    ),
                  ),
                  Icon(
                    Icons.arrow_forward_ios,
                    color: theme.colorScheme.secondary,
                    size: 14.sp,
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}