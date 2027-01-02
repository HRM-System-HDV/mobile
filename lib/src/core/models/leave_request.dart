/// Yêu cầu nội bộ — integration-service `types` = leave/advance/shift_swap/work_supplement.
/// `status`: pending/approved/rejected. Id và branchId/employeeId là UUID.
/// Duyệt/từ chối tự sinh thông báo. Chỉ xóa khi đang pending.
class LeaveRequestModel {
  final String id;
  final String type;
  final String employeeId;
  final String? branchId;
  final String? targetEmployeeId;
  final String? sourceShiftId;
  final String? targetShiftId;
  final RequestShiftSummary? sourceShift;
  final RequestShiftSummary? targetShift;
  final String? senderName;
  final String? recipientName;
  final String? requestedCheckIn;
  final String? requestedCheckOut;
  final String title;
  final String content;
  final String? attachmentUrl;
  final String? leaveStartDate;
  final String? leaveEndDate;
  final String status;

  /// Chế độ duyệt hiện tại của đơn đang chờ (chỉ có với shift_swap):
  /// `mutual_acceptance` = người được nhờ phản hồi qua accept/decline,
  /// `manager_approval` = quản lý duyệt qua approve/reject. QUYẾT ĐỊNH NÚT BẤM
  /// THEO GIÁ TRỊ NÀY, không suy từ cấu hình chấm công toàn cục.
  final String? shiftSwapMode;
  final String? reviewedBy;
  final String? reviewNote;
  final String? createdAt;
  final String? updatedAt;

  const LeaveRequestModel({
    required this.id,
    required this.type,
    required this.employeeId,
    this.branchId,
    this.targetEmployeeId,
    this.sourceShiftId,
    this.targetShiftId,
    this.sourceShift,
    this.targetShift,
    this.senderName,
    this.recipientName,
    this.requestedCheckIn,
    this.requestedCheckOut,
    required this.title,
    required this.content,
    this.attachmentUrl,
    this.leaveStartDate,
    this.leaveEndDate,
    required this.status,
    this.shiftSwapMode,
    this.reviewedBy,
    this.reviewNote,
    this.createdAt,
    this.updatedAt,
  });

  factory LeaveRequestModel.fromJson(Map<String, dynamic> j) =>
      LeaveRequestModel(
        id: j['id']?.toString() ?? '',
        type: j['type']?.toString() ?? 'leave',
        employeeId: j['employeeId']?.toString() ?? '',
        branchId: j['branchId']?.toString(),
        targetEmployeeId: j['targetEmployeeId']?.toString(),
        sourceShiftId: j['sourceShiftId']?.toString(),
        targetShiftId: j['targetShiftId']?.toString(),
        sourceShift: RequestShiftSummary.fromJson(j['sourceShift']),
        targetShift: RequestShiftSummary.fromJson(j['targetShift']),
        senderName: j['senderName']?.toString(),
        recipientName: j['recipientName']?.toString(),
        requestedCheckIn: j['requestedCheckIn']?.toString(),
        requestedCheckOut: j['requestedCheckOut']?.toString(),
        title: j['title']?.toString() ?? '',
        content: j['content']?.toString() ?? '',
        attachmentUrl: j['attachmentUrl']?.toString(),
        leaveStartDate: j['leaveStartDate']?.toString(),
        leaveEndDate: j['leaveEndDate']?.toString(),
        status: j['status']?.toString() ?? 'pending',
        shiftSwapMode: j['shiftSwapMode']?.toString(),
        reviewedBy: j['reviewedBy']?.toString(),
        reviewNote: j['reviewNote']?.toString(),
        createdAt: j['createdAt']?.toString(),
        updatedAt: j['updatedAt']?.toString(),
      );
}

class RequestShiftSummary {
  final String? name;
  final String? date;
  final String? time;
  final String? branch;

  const RequestShiftSummary({this.name, this.date, this.time, this.branch});

  static RequestShiftSummary? fromJson(Object? json) {
    if (json is! Map<String, dynamic>) return null;
    final start = json['start']?.toString() ?? '';
    final end = json['end']?.toString() ?? '';
    return RequestShiftSummary(
      name: json['name']?.toString(),
      date: json['date']?.toString(),
      time: start.isNotEmpty && end.isNotEmpty ? '$start - $end' : null,
      branch: json['branchId']?.toString(),
    );
  }
}
