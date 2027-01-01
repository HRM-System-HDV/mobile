import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import '../../core/constants/colors.dart';
import '../../core/models/payslip.dart';
import '../../core/network/api_client.dart';
import '../../core/state/user_scope.dart';
import '../../core/utils/date_format.dart';
import '../../core/widgets/action_option_tile.dart';
import '../attendance/attendance_repository.dart';
import '../schedule/shift_repository.dart';
import 'salary_repository.dart';

class WorkLogItem {
  final String date;
  final String checkIn;
  final String checkOut;
  final double? hours;
  final int? basePay;
  final String status;

  const WorkLogItem({
    required this.date,
    required this.checkIn,
    required this.checkOut,
    required this.hours,
    required this.basePay,
    required this.status,
  });
}

class SalaryScreen extends StatefulWidget {
  const SalaryScreen({super.key, this.api});

  final ApiClient? api;

  @override
  State<SalaryScreen> createState() => _SalaryScreenState();
}

class _SalaryScreenState extends State<SalaryScreen> {
  late String _selectedMonth;
  late List<String> _months;
  final List<WorkLogItem> _workLogs = [];
  int _assignedShiftCount = 0;
  double _assignedHours = 0.0;
  int _workedShiftCount = 0;
  double _workedHours = 0.0;
  double? _earnedSalary;
  double? _attendancePenalty;

  late final SalaryRepository _salaryRepository = SalaryRepository(api: widget.api);
  List<PayslipModel> _apiPayslips = const [];
  String? _lastEmployeeId;
  int _loadVersion = 0;
  bool _submittingPayslipAction = false;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    final cur = 'Tháng ${now.month.toString().padLeft(2, '0')}/${now.year}';
    final prev1 = DateTime(now.year, now.month - 1, 1);
    final m1 = 'Tháng ${prev1.month.toString().padLeft(2, '0')}/${prev1.year}';
    final prev2 = DateTime(now.year, now.month - 2, 1);
    final m2 = 'Tháng ${prev2.month.toString().padLeft(2, '0')}/${prev2.year}';
    _selectedMonth = '$cur (Hiện tại)';
    _months = ['$cur (Hiện tại)', m1, m2];
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final empId = UserScope.currentUser(context)?.employeeId;
    if (_lastEmployeeId != empId) {
      _lastEmployeeId = empId;
      _loadPayslips();
    }
  }

  String _monthQuery(String label) {
    final m = RegExp(r'(\d{2})/(\d{4})').firstMatch(label);
    if (m != null) {
      return '${m.group(2)}-${m.group(1)}';
    }
    return '';
  }

  /// `attendance.checkIn/checkOut` là mốc thời gian ISO có múi giờ, UI cần HH:mm.
  String _timeOfHm(String? raw) {
    final d = parseVnDate(raw);
    if (d == null) return '--:--';
    return '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
  }

  PayslipModel? get _currentPayslip {
    final q = _monthQuery(_selectedMonth);
    for (final p in _apiPayslips) {
      if (p.month == q || p.month == q.split('-').reversed.join('-')) return p;
    }
    // Không có phiếu đúng kỳ thì KHÔNG hiển thị phiếu của kỳ khác (trước đây
    // lấy payslips.first nên người dùng thấy số tiền của kỳ khác dưới nhãn
    // kỳ đang chọn).
    return null;
  }

  Future<void> _loadPayslips() async {
    // Mọi tuyến nghiệp vụ (payslip/shift/attendance) lọc theo UUID nhân sự,
    // không dùng id tài khoản từ identity-service.
    final version = ++_loadVersion;
    setState(() {
      _apiPayslips = [];
      _earnedSalary = null;
      _attendancePenalty = null;
      _workLogs.clear();
      _workedShiftCount = 0;
      _workedHours = 0;
      _assignedShiftCount = 0;
      _assignedHours = 0;
    });
    final employeeId = UserScope.currentUser(context)?.employeeId;
    final q = _monthQuery(_selectedMonth);
    Object? firstError;
    try {
      final items = await _salaryRepository.getPayslips(
        employeeId: employeeId,
        month: q.isNotEmpty ? q : null,
      );
      final selected = items.where((item) => item.month == q || item.month == q.split('-').reversed.join('-')).firstOrNull;
      final fresh = selected == null ? null : await _salaryRepository.getPayslip(selected.id);
      if (mounted && version == _loadVersion) {
        setState(() => _apiPayslips = fresh == null ? [] : [fresh]);
      }
    } catch (e) {
      firstError ??= e;
      if (mounted && version == _loadVersion) setState(() => _apiPayslips = []);
    }

    // Tải danh sách ca làm việc để tính số ca/giờ được phân công
    try {
      final allShifts = await ShiftRepository(api: widget.api).getShifts(employeeId: employeeId);
      int shiftCount = 0;
      double hoursCount = 0.0;
      bool hoursUnknown = false;
      for (final s in allShifts) {
        if (s.isCancelled) continue;
        // Lọc theo tháng đang chọn (YYYY-MM) theo ngày làm việc của ca
        final shiftDate = parseVnDate(s.workDate);
        if (q.isNotEmpty && shiftDate != null) {
          final shiftMonth =
              '${shiftDate.year}-${shiftDate.month.toString().padLeft(2, '0')}';
          if (shiftMonth != q) continue;
        }
        shiftCount++;
        final pStart = s.scheduledStart.split(':');
        final pEnd = s.scheduledEnd.split(':');
        if (pStart.length == 2 && pEnd.length == 2) {
          final m1 = (int.tryParse(pStart[0]) ?? 0) * 60 + (int.tryParse(pStart[1]) ?? 0);
          final m2 = (int.tryParse(pEnd[0]) ?? 0) * 60 + (int.tryParse(pEnd[1]) ?? 0);
          if (m2 > m1) {
            hoursCount += (m2 - m1) / 60.0;
          } else {
            hoursUnknown = true;
          }
        } else {
          hoursUnknown = true;
        }
      }
      if (mounted && version == _loadVersion) {
        setState(() {
          _assignedShiftCount = shiftCount;
          // Có ca không xác định được giờ thì không hiển thị tổng thiếu chính xác.
          _assignedHours = hoursUnknown ? 0.0 : hoursCount;
        });
      }
    } catch (e) {
      firstError ??= e;
      if (mounted && version == _loadVersion) {
        setState(() {
          _assignedShiftCount = 0;
          _assignedHours = 0.0;
        });
      }
    }

    try {
      final atts = await AttendanceRepository(api: widget.api).getAttendance(
        employeeId: employeeId,
        month: q.isNotEmpty ? q : null,
      );
      final logs = <WorkLogItem>[];
      int doneShifts = 0;
      double doneHours = 0.0;
      bool hoursUnknown = false;
      bool payUnknown = false;
      double earnedSalary = 0;
      double penalty = 0;
      for (final a in atts) {
        // Lọc theo tháng đang chọn (YYYY-MM) theo ngày làm việc của bản ghi
        final attDate = parseVnDate(a.workDate);
        if (q.isNotEmpty && attDate != null) {
          final attMonth =
              '${attDate.year}-${attDate.month.toString().padLeft(2, '0')}';
          if (attMonth != q) continue;
        }
        final date = a.workDate.trim().isNotEmpty ? toVnDate(a.workDate) : '—';
        final checkIn = _timeOfHm(a.checkIn);
        final checkOut = _timeOfHm(a.checkOut);
        double? hours;
        final tIn = parseVnDate(a.checkIn);
        final tOut = parseVnDate(a.checkOut);
        if (tIn != null && tOut != null) {
          final diff = tOut.difference(tIn).inMinutes;
          if (diff > 0) hours = diff / 60.0;
        }
        final needsReview = a.status == 'needs_review' ||
            (tIn != null && tOut != null && !tOut.isAfter(tIn));
        final completed = !needsReview && tIn != null && tOut != null;
        final earned = completed ? a.earnedSalary : null;
        if (completed) {
          doneShifts++;
          final seconds = a.workedSeconds;
          final paidHours = seconds != null && seconds.isFinite && seconds > 0
              ? seconds / 3600
              : hours;
          if (paidHours != null) {
            doneHours += paidHours;
          } else {
            hoursUnknown = true;
          }
          if (earned != null && earned.isFinite && a.penaltyAmount.isFinite) {
            earnedSalary += earned;
            penalty += a.penaltyAmount;
          } else {
            payUnknown = true;
          }
        }

        final status = switch (a.status) {
          _ when needsReview => 'Cần đối soát',
          'late' => 'Đi trễ',
          'early_leave' => 'Về sớm',
          'late_early_leave' => 'Trễ và về sớm',
          'missed' => 'Vắng mặt',
          _ => 'Đúng giờ',
        };
        logs.add(WorkLogItem(
          date: date,
          checkIn: checkIn,
          checkOut: checkOut,
          hours: hours != null ? double.parse(hours.toStringAsFixed(1)) : null,
          basePay: earned != null && earned.isFinite ? earned.round() : null,
          status: status,
        ));
      }
      if (mounted && version == _loadVersion) {
        setState(() {
          _workLogs.clear();
          _workLogs.addAll(logs);
          _workedShiftCount = doneShifts;
          _workedHours = hoursUnknown ? 0.0 : doneHours;
          _earnedSalary = doneShifts > 0 && !payUnknown ? earnedSalary : null;
          _attendancePenalty = doneShifts > 0 && !payUnknown ? penalty : null;
        });
      }
    } catch (e) {
      firstError ??= e;
      if (mounted && version == _loadVersion) {
        setState(() {
          _workLogs.clear();
          _workedShiftCount = 0;
          _workedHours = 0.0;
        });
      }
    }

    if (firstError != null && version == _loadVersion) {
      _showError('Không tải đủ dữ liệu lương: '
          '${firstError is ApiException ? firstError.message : firstError}');
    }
  }

  Future<void> _handlePayslipAction(PayslipModel payslip, {required bool complain}) async {
    if (_submittingPayslipAction) return;
    setState(() => _submittingPayslipAction = true);
    try {
      if (complain) {
        var message = '';
        final accepted = await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: const Text('Khiếu nại phiếu lương'),
            content: TextField(
              autofocus: true,
              maxLines: 4,
              maxLength: 2000,
              onChanged: (value) => message = value,
              decoration: const InputDecoration(hintText: 'Nội dung gửi quản trị viên'),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Hủy')),
              TextButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Gửi')),
            ],
          ),
        );
        if (!mounted || accepted != true) return;
        if (message.trim().isEmpty) {
          _showError('Vui lòng nhập nội dung khiếu nại.');
          return;
        }
        await _salaryRepository.complainPayslip(payslip.id, message.trim());
      } else {
        final accepted = await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: const Text('Chốt phiếu lương'),
            content: Text('Bạn xác nhận phiếu lương kỳ ${payslip.month}?'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Hủy')),
              TextButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Xác nhận')),
            ],
          ),
        );
        if (!mounted || accepted != true) return;
        await _salaryRepository.confirmPayslip(payslip.id);
        if (mounted) await _loadPayslips();
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(complain ? 'Đã gửi khiếu nại đến quản trị viên.' : 'Đã chốt phiếu lương.'),
        ));
      }
    } catch (error) {
      _showError(error is ApiException ? error.message : 'Không thực hiện được thao tác. Vui lòng thử lại.');
    } finally {
      if (mounted) setState(() => _submittingPayslipAction = false);
    }
  }

  void _showError(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        backgroundColor: AppColors.error,
        content: Text('❌ $message'),
        duration: const Duration(seconds: 4),
      ),
    );
  }

  String _formatCurrency(int amount) {    final str = amount.toString();
    final buffer = StringBuffer();
    int count = 0;
    for (int i = str.length - 1; i >= 0; i--) {
      buffer.write(str[i]);
      count++;
      if (count % 3 == 0 && i != 0) {
        buffer.write('.');
      }
    }
    return '${buffer.toString().split('').reversed.join('')} đ';
  }

  @override
  Widget build(BuildContext context) {
    final payslip = _currentPayslip;
    final statusLabel = switch (payslip?.status) {
      'pending_confirmation' => 'Chưa chốt',
      'confirmed' => 'Đã chốt',
      'paid' => 'Đã thanh toán',
      _ => '—',
    };
    final basePay = payslip?.baseSalary ?? _earnedSalary;
    final penalty = payslip?.totalPenalty ?? _attendancePenalty;
    final netSalary = payslip?.netSalary ??
        (_earnedSalary == null || _attendancePenalty == null
            ? null
            : _earnedSalary!.round() - _attendancePenalty!.round());
    // Màn này chỉ hiển thị phiếu lương của chính mình (fetch theo employeeId
    // của phiên) nên tiêu đề không được hứa "chi nhánh" cho quản lý.
    const String pageTitle = 'Kỳ lương';

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text(pageTitle),
        backgroundColor: Colors.white,
        centerTitle: true,
        elevation: 0,
      ),
      body: RefreshIndicator(
        onRefresh: _loadPayslips,
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 1. Month Picker Dropdown
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.grey.shade200),
              ),
              child: DropdownButtonHideUnderline(
                child: DropdownButton<String>(
                  isExpanded: true,
                  value: _months.firstWhere(
                    (m) => m.startsWith(_selectedMonth),
                    orElse: () => _months.first,
                  ),
                  icon: const FaIcon(FontAwesomeIcons.chevronDown, color: AppColors.primary),
                  items: _months.map((m) {
                    return DropdownMenuItem<String>(
                      value: m,
                      child: Text(
                        'Kỳ: $m',
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                      ),
                    );
                  }).toList(),
                  onChanged: (val) {
                    if (val != null) {
                      final parts = val.split(' ');
                      setState(() {
                        _selectedMonth = '${parts[0]} ${parts[1]}';
                      });
                      _loadPayslips();
                    }
                  },
                ),
              ),
            ),
            const SizedBox(height: 16),

            // 2. Main Net Salary Card
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [AppColors.successGreen, AppColors.successDark],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(16),
                boxShadow: [
                  BoxShadow(
                    color: AppColors.successGreen.withValues(alpha: 0.3),
                    blurRadius: 12,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'TẠM TÍNH THỰC LĨNH',
                    style: TextStyle(
                      color: Colors.white70,
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 1,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    netSalary == null ? '—' : _formatCurrency(netSalary.round()),
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 28,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        _currentPayslip != null
                            ? 'Trạng thái: $statusLabel'
                            : netSalary != null ? 'Tạm tính theo chấm công' : '—',
                        style: const TextStyle(color: Colors.white, fontSize: 12),
                      ),
                      Text('Kỳ: ${_monthQuery(_selectedMonth)}', style: const TextStyle(color: Colors.white70, fontSize: 12)),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),

            // 3. Salary Breakdown
            _buildSectionHeader('Chi tiết các khoản thu nhập'),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: Colors.grey.shade200),
              ),
              child: Column(
                children: [
                  _buildSalaryRow('Lương cơ bản', basePay == null ? '—' : _formatCurrency(basePay.round())),
                  const Divider(height: 16),
                  _buildSalaryRow('Thưởng', _currentPayslip != null ? _formatCurrency(_currentPayslip!.bonus.toInt()) : '—', isPositive: true),
                  const Divider(height: 16),
                  _buildSalaryRow('Số giờ làm việc được phân công', _assignedHours > 0 ? '${_assignedHours.toStringAsFixed(1)} giờ' : '—'),
                  const Divider(height: 16),
                  _buildSalaryRow('Số ca làm việc được phân công', _assignedShiftCount > 0 ? '$_assignedShiftCount ca' : '—'),
                  const Divider(height: 16),
                  _buildSalaryRow('Số giờ làm việc tính lương', _workedHours > 0 ? '${_workedHours.toStringAsFixed(1)} giờ' : '—'),
                  const Divider(height: 16),
                  _buildSalaryRow('Số ca làm việc tính lương', _workedShiftCount > 0 ? '$_workedShiftCount ca' : '—'),
                  const Divider(height: 16),
                  _buildSalaryRow('Khấu trừ', penalty == null ? '—' : _formatCurrency(penalty.round()), isNegative: true),
                ],
              ),
            ),
            const SizedBox(height: 24),

            // 4. Daily Work Log
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                _buildSectionHeader('Nhật ký chấm công'),
                Text(
                  '${_workLogs.length} ca làm',
                  style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Container(
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: Colors.grey.shade200),
              ),
              child: _workLogs.isEmpty
                  ? const Padding(
                      padding: EdgeInsets.symmetric(vertical: 28, horizontal: 14),
                      child: Center(
                        child: Column(
                          children: [
                            Icon(Icons.event_note_outlined, size: 40, color: AppColors.textSecondary),
                            SizedBox(height: 10),
                            Text(
                              'Chưa có dữ liệu chấm công',
                              style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: AppColors.textPrimary),
                            ),
                          ],
                        ),
                      ),
                    )
                  : ListView.separated(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: _workLogs.length,
                separatorBuilder: (context, index) => const Divider(height: 1),
                itemBuilder: (context, index) {
                  final log = _workLogs[index];
                  bool isWarning = log.status.contains('Trễ');

                  return Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              log.date,
                              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                            ),
                            Text(
                              log.basePay != null ? _formatCurrency(log.basePay!) : '—',
                              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: AppColors.primary),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            Text(
                              'Vào: ${log.checkIn} - Ra: ${log.checkOut}${log.hours != null ? ' (${log.hours}h)' : ''}',
                              style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                            ),
                            const Spacer(),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: isWarning
                                    ? Colors.orange.withValues(alpha: 0.12)
                                    : AppColors.success.withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Text(
                                log.status,
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.bold,
                                  color: isWarning ? Colors.orange.shade800 : AppColors.success,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
            if (payslip != null && UserScope.currentUser(context)?.employeeId == payslip.employeeId) ...[
              const SizedBox(height: 16),
              _buildSectionHeader('Tùy chọn'),
              const SizedBox(height: 10),
              if (payslip.status == 'pending_confirmation') ...[
                ActionOptionTile(
                  title: 'Chốt phiếu lương',
                  icon: FontAwesomeIcons.lock,
                  color: AppColors.primary,
                  bgColor: AppColors.primary.withValues(alpha: 0.08),
                  onTap: _submittingPayslipAction
                      ? null
                      : () => _handlePayslipAction(payslip, complain: false),
                ),
                const SizedBox(height: 8),
              ],
              ActionOptionTile(
                title: 'Khiếu nại phiếu lương',
                icon: FontAwesomeIcons.triangleExclamation,
                color: AppColors.error,
                bgColor: AppColors.error.withValues(alpha: 0.08),
                onTap: _submittingPayslipAction
                    ? null
                    : () => _handlePayslipAction(payslip, complain: true),
              ),
            ],
            const SizedBox(height: 24),
          ],
        ),
      ),
    ),
  );
  }

  Widget _buildSectionHeader(String title) {
    return Text(
      title,
      style: const TextStyle(
        fontSize: 15,
        fontWeight: FontWeight.bold,
        color: AppColors.textPrimary,
      ),
    );
  }

  Widget _buildSalaryRow(String label, String amount, {bool isPositive = false, bool isNegative = false}) {
    Color amountColor = AppColors.textPrimary;
    if (isPositive) amountColor = AppColors.successGreen;
    if (isNegative) amountColor = AppColors.error;

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Expanded(
          child: Text(
            label,
            style: const TextStyle(fontSize: 13, color: AppColors.textPrimary),
          ),
        ),
        Text(
          amount,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.bold,
            color: amountColor,
          ),
        ),
      ],
    );
  }
}
