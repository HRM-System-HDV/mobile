import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import '../../core/constants/colors.dart';
import '../../core/models/branch.dart';
import '../../core/models/leave_request.dart';
import '../../core/network/api_client.dart';
import '../../core/state/user_scope.dart';
import '../../core/utils/date_format.dart';
import '../../core/widgets/action_option_tile.dart';
import '../approvals/approval_repository.dart';

enum ShiftRequestStatus { pending, accepted, rejected }

final _internalId = RegExp(
  r'[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}',
  caseSensitive: false,
);

String cleanShiftRequestText(String value) => value
    .replaceAll(
        RegExp(r'\s*\(mã\s+' + _internalId.pattern + r'[^)\n]*\)',
            caseSensitive: false),
        '')
    .replaceAll(_internalId, '')
    .replaceAll(RegExp(r' tại\s*\.(?=\s|$)'), '.')
    .trim();

class ShiftRequestDetailScreen extends StatefulWidget {
  final String requestId;
  final String title;
  final String senderName;
  final String senderRole;
  final String senderPhone;
  final String requestType; // 'cover' (Nhờ làm thay) hoặc 'swap' (Đổi ca)
  final String requestTime;

  // Ca của đồng nghiệp (bạn sẽ nhận)
  final String shiftName;
  final String shiftTime;
  final String shiftHours;
  final String shiftDate;
  final String branch;
  final String shiftRole;

  // Ca của bạn (dành cho swap - bạn sẽ nhượng lại)
  final String? swapShiftName;
  final String? swapShiftTime;
  final String? swapShiftHours;
  final String? swapShiftDate;
  final String? swapShiftBranch;
  final String? swapShiftRole;

  final String reason;
  final ShiftRequestStatus initialStatus;
  final Function(ShiftRequestStatus newStatus)? onStatusChanged;
  final ApprovalRepository? repository;

  const ShiftRequestDetailScreen({
    super.key,
    required this.requestId,
    required this.title,
    required this.senderName,
    required this.senderRole,
    this.senderPhone = '',
    this.requestType = 'cover',
    this.requestTime = '',
    required this.shiftName,
    required this.shiftTime,
    this.shiftHours = '',
    required this.shiftDate,
    required this.branch,
    this.shiftRole = '',
    this.swapShiftName,
    this.swapShiftTime,
    this.swapShiftHours,
    this.swapShiftDate,
    this.swapShiftBranch,
    this.swapShiftRole,
    required this.reason,
    this.initialStatus = ShiftRequestStatus.pending,
    this.onStatusChanged,
    this.repository,
  });

  @override
  State<ShiftRequestDetailScreen> createState() =>
      _ShiftRequestDetailScreenState();
}

class _ShiftRequestDetailScreenState extends State<ShiftRequestDetailScreen> {
  late ShiftRequestStatus _status;

  /// `false` = đơn thuộc chế độ quản lý duyệt, nhân viên được nhờ KHÔNG phản hồi
  /// được (integration-service chặn 403). `null` = chưa đọc được đơn từ API.
  bool? _peerCanRespond;
  LeaveRequestModel? _request;
  bool _sendingResponse = false;

  ApprovalRepository get _repository =>
      widget.repository ?? ApprovalRepository();

  @override
  void initState() {
    super.initState();
    _status = widget.initialStatus;
    if (widget.requestId.isNotEmpty) {
      _loadRequest();
    }
  }

  Future<void> _loadRequest() async {
    try {
      final row = await _repository.get(widget.requestId);
      if (!mounted) return;
      final me = UserScope.currentUser(context);
      setState(() {
        _peerCanRespond = row.shiftSwapMode == 'mutual_acceptance' &&
            me?.employeeId != null &&
            row.targetEmployeeId == me?.employeeId;
        _status = row.status == 'approved'
            ? ShiftRequestStatus.accepted
            : row.status == 'rejected'
                ? ShiftRequestStatus.rejected
                : ShiftRequestStatus.pending;
        _request = row;
      });
    } catch (_) {
      if (mounted) setState(() => _peerCanRespond = null);
    }
  }

  Future<void> _handleResponse(ShiftRequestStatus newStatus) async {
    if (_sendingResponse) return;
    setState(() => _sendingResponse = true);
    try {
      await _repository.respond(
        widget.requestId,
        accept: newStatus == ShiftRequestStatus.accepted,
      );
    } on ApiException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            backgroundColor: AppColors.error, content: Text('❌ ${e.message}')),
      );
      await _loadRequest();
      return;
    } finally {
      if (mounted) setState(() => _sendingResponse = false);
    }
    if (!mounted) return;
    setState(() => _status = newStatus);
    if (widget.onStatusChanged != null) {
      widget.onStatusChanged!(newStatus);
    }

    final isAccept = newStatus == ShiftRequestStatus.accepted;
    // Chấp nhận là lệnh đổi lịch phân ca thật (integration-service gọi
    // /api/shifts/swap trước khi ghi approved), nên báo rõ kết quả.
    final message = isAccept
        ? (_isCover
            ? '✅ Bạn đã nhận làm thay ca cho ${_senderName ?? "đồng nghiệp"} — lịch phân ca đã cập nhật!'
            : '✅ Bạn đã đổi ca với ${_senderName ?? "đồng nghiệp"} — lịch phân ca của hai bạn đã đổi!')
        : '❌ Bạn đã từ chối yêu cầu từ ${_senderName ?? "đồng nghiệp"}.';

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        backgroundColor: isAccept ? AppColors.success : AppColors.error,
        content: Text(message),
        duration: const Duration(seconds: 3),
      ),
    );
  }

  String? _present(String? value) {
    final text = cleanShiftRequestText(value ?? '');
    return text.isEmpty || text == '—' ? null : text;
  }

  String? get _senderName =>
      _present(_request?.senderName) ?? _present(widget.senderName);

  String? _branchLabel(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    return _present(branchById(raw).name);
  }

  RequestShiftSummary? _readSavedShift(String content, String label) {
    final line =
        content.split('\n').where((line) => line.startsWith(label)).firstOrNull;
    if (line == null) return null;
    final detail = RegExp(
      r'^(.*?)\s*\((\d{1,2}:\d{2}\s*[-–]\s*\d{1,2}:\d{2})\)\s+ngày\s+([\d/-]+)(?:\s+tại\s+(.+))?',
    ).firstMatch(line.substring(label.length).trim());
    if (detail == null) return null;
    return RequestShiftSummary(
      name: detail.group(1),
      time: detail.group(2),
      date: detail.group(3),
      branch: detail.group(4)?.replaceFirst(RegExp(r'\.$'), ''),
    );
  }

  String? _requestReason(String content) {
    final text = cleanShiftRequestText(content);
    final match = RegExp(r'(?:^|\n)Lý do:\s*([\s\S]*)$', caseSensitive: false)
        .firstMatch(text);
    if (match != null) return _present(match.group(1));
    if (text.startsWith('Nhờ ') || text.startsWith('Xin đổi ca với ')) {
      return null;
    }
    return _present(text);
  }

  bool get _isCover => _request?.type == 'shift_swap'
      ? (_request?.targetShiftId ?? '').isEmpty
      : widget.requestType == 'cover';

  @override
  Widget build(BuildContext context) {
    final isCover = _isCover;
    final content = _request?.content ?? widget.reason;
    final source = _request?.sourceShift;
    final target = _request?.targetShift;
    final savedSource = _readSavedShift(content, 'Ca của tôi:') ??
        (isCover
            ? _readSavedShift(
                content.replaceFirst(RegExp(r'^.*?làm thay ca:\s*'), 'Ca: '),
                'Ca:')
            : null);
    final savedTarget = _readSavedShift(content, 'Ca muốn nhận:');
    final requestBranch =
        _branchLabel(_request?.branchId) ?? _branchLabel(widget.branch);
    final reason = _requestReason(content);
    final statusColor = switch (_status) {
      ShiftRequestStatus.accepted => AppColors.success,
      ShiftRequestStatus.rejected => AppColors.error,
      ShiftRequestStatus.pending => Colors.amber.shade800,
    };
    final statusText = switch (_status) {
      ShiftRequestStatus.accepted => 'Đã chấp nhận',
      ShiftRequestStatus.rejected => 'Đã từ chối',
      ShiftRequestStatus.pending =>
        _request?.shiftSwapMode == 'manager_approval'
            ? 'Chờ quản lý duyệt'
            : 'Chờ phản hồi',
    };
    final canRespond =
        _status == ShiftRequestStatus.pending && _peerCanRespond == true;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title:
            Text(isCover ? 'Chi tiết nhờ làm thay' : 'Chi tiết yêu cầu đổi ca'),
        backgroundColor: Colors.white,
        centerTitle: true,
        leading: IconButton(
          icon: const FaIcon(FontAwesomeIcons.chevronLeft, size: 20),
          onPressed: () => Navigator.pop(context, _status),
          tooltip: 'Quay lại',
        ),
      ),
      body: RefreshIndicator(
        onRefresh: _loadRequest,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(16),
          children: [
            _card([
              Text(statusText,
                  style: TextStyle(
                      color: statusColor, fontWeight: FontWeight.bold)),
              _line('Người gửi', _senderName),
              _line('Người nhận', _present(_request?.recipientName)),
            ]),
            const SizedBox(height: 16),
            _shiftCard(
              isCover ? 'Ca cần làm thay' : 'Ca của người gửi',
              name: _present(savedSource?.name) ??
                  _present(source?.name) ??
                  _present(widget.shiftName),
              date: savedSource?.date ?? source?.date ?? widget.shiftDate,
              time: _present(savedSource?.time) ??
                  _present(source?.time) ??
                  _present(widget.shiftTime),
              branch: _branchLabel(savedSource?.branch) ??
                  _branchLabel(source?.branch) ??
                  requestBranch,
            ),
            if (!isCover) ...[
              const SizedBox(height: 16),
              _shiftCard(
                'Ca muốn đổi',
                name: _present(savedTarget?.name) ??
                    _present(target?.name) ??
                    _present(widget.swapShiftName),
                date: savedTarget?.date ?? target?.date ?? widget.swapShiftDate,
                time: _present(savedTarget?.time) ??
                    _present(target?.time) ??
                    _present(widget.swapShiftTime),
                branch: _branchLabel(savedTarget?.branch) ??
                    _branchLabel(target?.branch) ??
                    _branchLabel(widget.swapShiftBranch) ??
                    requestBranch,
              ),
            ],
            if (reason != null) ...[
              const SizedBox(height: 16),
              _card([
                const Text('Lý do / Lời nhắn',
                    style: TextStyle(fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                Text(reason),
              ]),
            ],
            if (canRespond) ...[
              const SizedBox(height: 20),
              _responseOptions(),
            ],
          ],
        ),
      ),
    );
  }

  Widget _shiftCard(String label,
      {String? name, String? date, String? time, String? branch}) {
    final formattedDate = toVnDate(date);
    return _card([
      Text(label,
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
      _line('Ca làm việc', name),
      _line('Ngày làm việc', _present(formattedDate)),
      _line('Khung giờ', time),
      _line('Chi nhánh', branch),
      if (name == null && _present(formattedDate) == null && time == null)
        const Padding(
          padding: EdgeInsets.only(top: 8),
          child: Text('Chưa có thông tin ngày và giờ của ca.'),
        ),
    ]);
  }

  Widget _line(String label, String? value) {
    if (value == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
              child: Text(label,
                  style: const TextStyle(color: AppColors.textSecondary))),
          Expanded(
            flex: 2,
            child: Text(value,
                textAlign: TextAlign.end,
                style: const TextStyle(fontWeight: FontWeight.w600)),
          ),
        ],
      ),
    );
  }

  Widget _card(List<Widget> children) => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Colors.grey.shade200),
        ),
        child: Column(
            crossAxisAlignment: CrossAxisAlignment.start, children: children),
      );

  Widget _responseOptions() => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Tùy chọn',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 10),
              ActionOptionTile(
                title: 'Chấp nhận',
                icon: FontAwesomeIcons.check,
                color: AppColors.primary,
                bgColor: AppColors.primary.withValues(alpha: 0.08),
                onTap: _sendingResponse
                    ? null
                    : () => _handleResponse(ShiftRequestStatus.accepted),
              ),
              const SizedBox(height: 8),
              ActionOptionTile(
                title: 'Từ chối',
                icon: FontAwesomeIcons.xmark,
                color: AppColors.error,
                bgColor: AppColors.error.withValues(alpha: 0.08),
                onTap: _sendingResponse
                    ? null
                    : () => _handleResponse(ShiftRequestStatus.rejected),
              ),
            ],
          ),
        ),
      );
}
