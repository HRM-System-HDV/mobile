import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:go_router/go_router.dart';
import '../../core/widgets/action_option_tile.dart';
import '../../core/constants/colors.dart';
import '../../core/network/api_client.dart';
import '../../core/models/leave_request.dart';
import '../../core/state/user_scope.dart';
import '../../core/utils/date_format.dart';
import '../attendance/attendance_repository.dart';
import '../leave_request/leave_repository.dart';
import 'schedule.dart';
import 'shift_form.dart';

class ShiftDetailScreen extends StatefulWidget {
  final ShiftDetail shift;
  final String date;
  final String dayOfWeek;
  final AttendanceRepository? attendanceRepository;
  final LeaveRepository? leaveRepository;

  const ShiftDetailScreen({
    super.key,
    required this.shift,
    required this.date,
    required this.dayOfWeek,
    this.attendanceRepository,
    this.leaveRepository,
  });

  @override
  State<ShiftDetailScreen> createState() => _ShiftDetailScreenState();
}

class _ShiftDetailScreenState extends State<ShiftDetailScreen> {
  String? _realCheckIn;
  String? _realCheckOut;
  double? _realPenalty;
  String? _loadError;
  String? _loadedKey;
  LeaveRequestModel? _pendingRequest;
  bool _checkingRequests = true;
  bool _requestLoadFailed = false;
  bool _canceling = false;

  LeaveRepository get _requests => widget.leaveRepository ?? LeaveRepository();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final key = '${UserScope.currentUser(context)?.id}:${widget.shift.id}';
    if (_loadedKey != key) {
      _loadedKey = key;
      _loadAttendance();
      _loadPendingRequest();
    }
  }

  Future<void> _loadAttendance() async {
    // Chỉ đọc chấm công của chính người đăng nhập để không hiện giờ công của đồng nghiệp.
    final uid = UserScope.currentUser(context)?.employeeId;
    try {
      if (uid == null || uid.isEmpty) {
        throw const ApiException('NO_EMPLOYEE', 'Tài khoản chưa gắn hồ sơ nhân sự', 400);
      }
      final records = await (widget.attendanceRepository ?? AttendanceRepository()).getAttendance(employeeId: uid);
      if (!mounted) return;
      final match = records.where((r) => r.shiftId == widget.shift.id || r.shiftId == widget.shift.shiftName).firstOrNull;
      setState(() {
        _realCheckIn = match?.checkIn;
        _realCheckOut = match?.checkOut;
        _realPenalty = match?.penaltyAmount;
        _loadError = null;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _loadError = e is ApiException ? e.message : 'Không kết nối được máy chủ';
        });
      }
    }
  }

  bool _matchesOwnShift(LeaveRequestModel request, String employeeId) {
    final shift = widget.shift;
    if (request.status != 'pending') return false;
    if (request.type == 'shift_swap') {
      return (request.employeeId == employeeId && request.sourceShiftId == shift.id) ||
          (request.targetEmployeeId == employeeId && request.targetShiftId == shift.id);
    }
    if (request.type != 'leave' || request.employeeId != employeeId) return false;
    if ((request.sourceShiftId ?? '').isNotEmpty) return request.sourceShiftId == shift.id;
    if (!request.title.startsWith('Xin nghỉ ca:') ||
        toVnDate(request.leaveStartDate) != toVnDate(widget.date)) {
      return false;
    }
    final times = RegExp(r'^Xin nghỉ ca: .*?\((\d{2}:\d{2})\s*-\s*(\d{2}:\d{2})\) ngày')
        .firstMatch(request.content);
    return times?.group(1) == shift.startTime && times?.group(2) == shift.endTime;
  }

  Future<void> _loadPendingRequest() async {
    final employeeId = UserScope.currentUser(context)?.employeeId;
    final key = _loadedKey;
    if (employeeId == null || employeeId.isEmpty || widget.shift.id.isEmpty) {
      setState(() => _checkingRequests = false);
      return;
    }
    setState(() {
      _checkingRequests = true;
      _requestLoadFailed = false;
    });
    try {
      final rows = await _requests.getRequests(shiftId: widget.shift.id);
      if (!mounted || key != _loadedKey) return;
      setState(() {
        _pendingRequest = rows.where((row) => _matchesOwnShift(row, employeeId)).firstOrNull;
      });
    } catch (_) {
      if (mounted && key == _loadedKey) setState(() => _requestLoadFailed = true);
    } finally {
      if (mounted && key == _loadedKey) setState(() => _checkingRequests = false);
    }
  }

  Future<void> _cancelRequest() async {
    final request = _pendingRequest;
    if (request == null || _canceling) return;
    setState(() => _canceling = true);
    try {
      await _requests.cancelRequest(request.id);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Đã hủy yêu cầu')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e is ApiException ? e.message : 'Không hủy được yêu cầu')),
      );
    } finally {
      if (mounted) {
        await _loadPendingRequest();
        if (mounted) setState(() => _canceling = false);
      }
    }
  }

  Future<void> _navigateToForm(ShiftActionType type) async {
    await context.push('/schedule/form', extra: {
      'shift': widget.shift,
      'date': widget.date,
      'dayOfWeek': widget.dayOfWeek,
      'actionType': type,
    });
    if (mounted) await _loadPendingRequest();
  }

  @override
  Widget build(BuildContext context) {
    final shift = widget.shift;

    final Color statusColor = ScheduleService.getStatusColor(shift.status);
    final String statusText = ScheduleService.getStatusLabel(shift.status);

    // Chỉ dùng dữ liệu chấm công thật từ API.
    // Khi chưa có dữ liệu thật thì hiển thị '—' (chưa chấm công), không dùng giờ mẫu.
    String timeLabel(String? raw) {
      final d = parseVnDate(raw);
      return d == null ? '—' : '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
    }
    final checkIn = timeLabel(_realCheckIn);
    final checkOut = timeLabel(_realCheckOut);
    final start = parseVnDate(_realCheckIn);
    final end = parseVnDate(_realCheckOut);
    final tongGioTinhCong = start != null && end != null && !end.isBefore(start)
        ? '${(end.difference(start).inMinutes / 60).toStringAsFixed(1)} giờ'
        : '—';
    // API chấm công chưa trả trường nguồn công.
    const String nguonCong = '—';

    final user = UserScope.currentUser(context);
    final bool isHourly = user?.isHourlySalary ?? true;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Chi tiết ca làm việc'),
        backgroundColor: Colors.white,
        centerTitle: true,
        elevation: 0,
        leading: IconButton(
          icon: const FaIcon(FontAwesomeIcons.chevronLeft, size: 20, color: AppColors.textPrimary),
          onPressed: () => Navigator.pop(context),
          tooltip: 'Quay lại',
        ),
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          await Future.wait([_loadAttendance(), _loadPendingRequest()]);
        },
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(16.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // ── Header tổng quan gọn gàng ─────────────────────────
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: Colors.grey.shade200),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.03),
                      blurRadius: 8,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
                child: Row(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: AppColors.primary.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Center(
                        child: FaIcon(FontAwesomeIcons.clock, color: AppColors.primary, size: 20),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            shift.shiftName,
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                              color: AppColors.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            '${widget.dayOfWeek}, ${toVnDate(widget.date)} • ${shift.timeRange}',
                            style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                      decoration: BoxDecoration(
                        color: statusColor.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        statusText,
                        style: TextStyle(
                          color: statusColor,
                          fontWeight: FontWeight.bold,
                          fontSize: 11.5,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),

              // ── Thông tin chấm công ───────────────────────────────
              const Text(
                'Thông tin chấm công',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: AppColors.textPrimary),
              ),
              const SizedBox(height: 10),
              if (_loadError != null) ...[
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.error.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    'Không tải được dữ liệu chấm công: $_loadError',
                    style: const TextStyle(fontSize: 12.5, color: AppColors.error),
                  ),
                ),
                const SizedBox(height: 10),
              ],
              Container(
                padding: const EdgeInsets.symmetric(vertical: 4),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: Colors.grey.shade200),
                ),
                child: Column(
                  children: [
                    _buildInfoRow(FontAwesomeIcons.calendarDay, 'Ngày tính công',
                        '${toVnDate(widget.date)} (${widget.dayOfWeek})'),
                    _divider(),
                    _buildInfoRow(FontAwesomeIcons.user, 'Nhân viên',
                        UserScope.currentUser(context)?.name ?? '—'),
                    _divider(),
                    _buildInfoRow(FontAwesomeIcons.briefcase, 'Ca làm việc', shift.shiftName),
                    _divider(),
                    _buildInfoRow(FontAwesomeIcons.rightToBracket, 'Giờ check-in tính công', checkIn),
                    _divider(),
                    _buildInfoRow(FontAwesomeIcons.rightFromBracket, 'Giờ check-out tính công', checkOut),
                    _divider(),
                    _buildInfoRow(FontAwesomeIcons.stopwatch, 'Số giờ tính công', tongGioTinhCong),
                    _divider(),
                    _buildInfoRow(FontAwesomeIcons.flag, 'Trạng thái', statusText,
                        valueColor: statusColor),
                    _divider(),
                    _buildInfoRow(FontAwesomeIcons.fileLines, 'Nguồn công', nguonCong),
                    if (shift.status == 'completed') ...[
                      _divider(),
                      _buildInfoRow(
                        FontAwesomeIcons.moneyBillWave,
                        'Cơ chế tính lương',
                        isHourly
                            ? 'Theo giờ'
                            : 'Lương cơ bản tháng',
                      ),
                      _divider(),
                      if (isHourly)
                        // API chấm công không trả thu nhập từng ca nên không tự tính tiền công.
                        _buildInfoRow(
                          FontAwesomeIcons.circleDollarToSlot,
                          'Thu nhập ca cộng vào',
                          '—',
                        )
                      else
                        _buildInfoRow(
                          FontAwesomeIcons.circleExclamation,
                          'Khấu trừ phạt ca',
                          _realPenalty != null ? '${_formatCurrency(_realPenalty!)} ₫' : '—',
                          valueColor: _realPenalty != null && _realPenalty! > 0 ? Colors.red.shade700 : null,
                        ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 24),

              // ── Tác vụ ───────────────────────────────────────────
              if (_checkingRequests)
                const Text('Đang kiểm tra yêu cầu của ca...')
              else if (_requestLoadFailed)
                TextButton(
                  onPressed: _loadPendingRequest,
                  child: const Text('Không tải được yêu cầu. Thử lại'),
                )
              else if (_pendingRequest case final request?) ...[
                Text(
                  request.type == 'leave'
                      ? 'Đang chờ xử lý yêu cầu nghỉ ca'
                      : request.targetShiftId != null
                          ? 'Đang chờ xử lý yêu cầu đổi ca'
                          : 'Đang chờ xử lý yêu cầu nhờ làm thay',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 10),
                ActionOptionTile(
                  title: _canceling ? 'Đang hủy...' : 'Hủy yêu cầu',
                  icon: FontAwesomeIcons.xmark,
                  color: AppColors.error,
                  bgColor: AppColors.error.withValues(alpha: 0.08),
                  onTap: _canceling ? null : _cancelRequest,
                ),
              ] else if (shift.status == 'upcoming') ...[
                const Text(
                  'Tùy chọn',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: AppColors.textPrimary),
                ),
                const SizedBox(height: 10),
                ActionOptionTile(
                  title: 'Nhờ làm thay',
                  icon: FontAwesomeIcons.userPlus,
                  color: Colors.orange.shade800,
                  bgColor: Colors.orange.shade50,
                  onTap: () => _navigateToForm(ShiftActionType.cover),
                ),
                const SizedBox(height: 8),
                ActionOptionTile(
                  title: 'Đổi ca làm việc',
                  icon: FontAwesomeIcons.arrowsLeftRight,
                  color: AppColors.primary,
                  bgColor: AppColors.primary.withValues(alpha: 0.08),
                  onTap: () => _navigateToForm(ShiftActionType.swap),
                ),
                const SizedBox(height: 8),
                ActionOptionTile(
                  title: 'Xin nghỉ ca',
                  icon: FontAwesomeIcons.calendarXmark,
                  color: Colors.red.shade700,
                  bgColor: Colors.red.shade50,
                  onTap: () => _navigateToForm(ShiftActionType.leave),
                ),
              ] else if (shift.status == 'missed') ...[
                ActionOptionTile(
                  title: 'Bổ sung chấm công',
                  icon: FontAwesomeIcons.calendarPlus,
                  color: Colors.orange.shade700,
                  bgColor: Colors.orange.shade50,
                  onTap: () {
                    context.push('/attendance/adjustment');
                  },
                ),
              ] else ...[
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: Colors.grey.shade200),
                  ),
                  child: Row(
                    children: [
                      FaIcon(
                        shift.status == 'completed' ? FontAwesomeIcons.circleCheck : FontAwesomeIcons.circleInfo,
                        color: shift.status == 'completed' ? AppColors.success : AppColors.primary,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          shift.status == 'completed'
                              ? 'Ca làm việc đã hoàn thành và được ghi nhận công.'
                              : 'Ca làm việc đang diễn ra.',
                          style: const TextStyle(fontSize: 13, color: AppColors.textSecondary),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 30),
            ],
          ),
        ),
      ),
    );
  }

  String _formatCurrency(num value) {
    final str = value.toInt().toString();
    return str.replaceAllMapped(RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'), (m) => '${m[1]}.');
  }

  Widget _divider() => const Divider(height: 1, indent: 16, endIndent: 16);

  Widget _buildInfoRow(FaIconData icon, String label, String value, {Color? valueColor}) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
      child: Row(
        children: [
          FaIcon(icon, size: 17, color: AppColors.textSecondary),
          const SizedBox(width: 10),
          SizedBox(
            width: 155,
            child: Text(
              label,
              style: const TextStyle(fontSize: 13, color: AppColors.textSecondary, fontWeight: FontWeight.w500),
            ),
          ),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.bold,
                color: valueColor ?? AppColors.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }

}
