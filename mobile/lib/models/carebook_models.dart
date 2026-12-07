class ApiException implements Exception {
  final int statusCode;
  final String message;

  const ApiException(this.statusCode, this.message);

  @override
  String toString() => message;
}

class UserSession {
  final String token;
  final String userId;
  final String email;
  final String name;
  final String phone;
  final String role; // 'patient' | 'doctor'
  final String? doctorId;
  final String authMode;
  final String bloodGroup;
  final String address;

  const UserSession({
    required this.token,
    required this.userId,
    required this.email,
    required this.name,
    this.phone = '',
    required this.role,
    required this.doctorId,
    required this.authMode,
    this.bloodGroup = 'O+',
    this.address = 'Guwahati, Assam',
  });

  bool get isDoctor => role == 'doctor';
  bool get isPatient => role == 'patient';

  factory UserSession.fromLoginJson(Map<String, dynamic> json) {
    final user = Map<String, dynamic>.from(json['user'] as Map);
    return UserSession(
      token: (json['token'] ?? '') as String,
      userId: (user['userId'] ?? '') as String,
      email: (user['email'] ?? '') as String,
      name: (user['name'] ?? '') as String,
      phone: (user['phone'] ?? '') as String,
      role: (user['role'] ?? 'patient') as String,
      doctorId: user['doctorId'] as String?,
      authMode: (json['authMode'] ?? 'demo-jwt') as String,
    );
  }

  UserSession copyWith({
    String? name,
    String? phone,
    String? bloodGroup,
    String? address,
  }) {
    return UserSession(
      token: token,
      userId: userId,
      email: email,
      name: name ?? this.name,
      phone: phone ?? this.phone,
      role: role,
      doctorId: doctorId,
      authMode: authMode,
      bloodGroup: bloodGroup ?? this.bloodGroup,
      address: address ?? this.address,
    );
  }
}

class Doctor {
  final String doctorId;
  final String name;
  final String specialty;
  final String qualification;
  final int experienceYears;
  final String experienceLabel;
  final int fee;
  final String rating;
  final int reviewsCount;
  final String patientsCount;
  final String clinicName;
  final String clinicAddress;
  final String initials;
  final String bio;

  const Doctor({
    required this.doctorId,
    required this.name,
    required this.specialty,
    this.qualification = 'MBBS, MD',
    required this.experienceYears,
    required this.experienceLabel,
    required this.fee,
    required this.rating,
    this.reviewsCount = 120,
    this.patientsCount = '250+',
    this.clinicName = 'CareBook Partner Clinic',
    this.clinicAddress = 'Guwahati, Assam',
    required this.initials,
    required this.bio,
  });

  factory Doctor.fromJson(Map<String, dynamic> json) {
    final expYears = (json['experienceYears'] as num?)?.toInt() ?? 5;
    return Doctor(
      doctorId: (json['doctorId'] ?? '') as String,
      name: (json['name'] ?? '') as String,
      specialty: (json['specialty'] ?? '') as String,
      qualification: (json['qualification'] ?? 'MBBS, MD') as String,
      experienceYears: expYears,
      experienceLabel: (json['experienceLabel'] ?? '$expYears years experience') as String,
      fee: (json['fee'] as num?)?.toInt() ?? 500,
      rating: (json['rating'] ?? '4.8').toString(),
      reviewsCount: (json['reviewsCount'] as num?)?.toInt() ?? 120,
      patientsCount: (json['patientsCount'] ?? '250+') as String,
      clinicName: (json['clinicName'] ?? 'CareBook Partner Clinic') as String,
      clinicAddress: (json['clinicAddress'] ?? 'Guwahati, Assam') as String,
      initials: (json['initials'] ?? 'DR') as String,
      bio: (json['bio'] ?? '') as String,
    );
  }
}

class DoctorSlot {
  final String slotId;
  final String slot;
  final int availableCount;
  final bool available;
  final bool booked;

  const DoctorSlot({
    required this.slotId,
    required this.slot,
    required this.availableCount,
    required this.available,
    required this.booked,
  });

  factory DoctorSlot.fromJson(Map<String, dynamic> json) {
    final count = (json['availableCount'] as num?)?.toInt() ?? 0;
    final avail = (json['available'] as bool?) ?? (count > 0);
    return DoctorSlot(
      slotId: (json['slotId'] ?? '') as String,
      slot: (json['slot'] ?? '') as String,
      availableCount: count,
      available: avail && count > 0,
      booked: (json['booked'] as bool?) ?? !(avail && count > 0),
    );
  }
}

class Appointment {
  final String appointmentId;
  final String patientId;
  final String patientName;
  final String doctorId;
  final String doctorName;
  final String specialty;
  final int fee;
  final int bookingFee;
  final int totalAmount;
  final String paymentMethod;
  final String paymentStatus;
  final String date;
  final String slot;
  final String reason;
  final String status; // BOOKED | CONFIRMED | COMPLETED | CANCELLED
  final String? prescriptionKey;
  final String? prescriptionFileName;
  final String? prescriptionContentType;
  final int? prescriptionSize;
  final String createdAt;
  final String updatedAt;

  const Appointment({
    required this.appointmentId,
    required this.patientId,
    required this.patientName,
    required this.doctorId,
    required this.doctorName,
    required this.specialty,
    required this.fee,
    this.bookingFee = 0,
    int? totalAmount,
    this.paymentMethod = 'CASH_AT_CLINIC',
    this.paymentStatus = 'PAY_AT_CLINIC',
    required this.date,
    required this.slot,
    required this.reason,
    required this.status,
    required this.createdAt,
    required this.updatedAt,
    this.prescriptionKey,
    this.prescriptionFileName,
    this.prescriptionContentType,
    this.prescriptionSize,
  }) : totalAmount = totalAmount ?? (fee + bookingFee);

  bool get canAccessPrescription => status == 'CONFIRMED' || status == 'COMPLETED';
  bool get hasUploadedFile => prescriptionKey != null && prescriptionKey!.isNotEmpty;

  factory Appointment.fromJson(Map<String, dynamic> json) {
    final fee = (json['fee'] as num?)?.toInt() ?? 500;
    final bookingFee = (json['bookingFee'] as num?)?.toInt() ?? 0;
    return Appointment(
      appointmentId: (json['appointmentId'] ?? '') as String,
      patientId: (json['patientId'] ?? '') as String,
      patientName: (json['patientName'] ?? 'Patient') as String,
      doctorId: (json['doctorId'] ?? '') as String,
      doctorName: (json['doctorName'] ?? '') as String,
      specialty: (json['specialty'] ?? '') as String,
      fee: fee,
      bookingFee: bookingFee,
      totalAmount: (json['totalAmount'] as num?)?.toInt() ?? (fee + bookingFee),
      paymentMethod: (json['paymentMethod'] ?? 'CASH_AT_CLINIC') as String,
      paymentStatus: (json['paymentStatus'] ?? 'PAY_AT_CLINIC') as String,
      date: (json['date'] ?? '') as String,
      slot: (json['slot'] ?? '') as String,
      reason: (json['reason'] ?? '') as String,
      status: (json['status'] ?? 'BOOKED') as String,
      prescriptionKey: json['prescriptionKey'] as String?,
      prescriptionFileName: json['prescriptionFileName'] as String?,
      prescriptionContentType: json['prescriptionContentType'] as String?,
      prescriptionSize: (json['prescriptionSize'] as num?)?.toInt(),
      createdAt: (json['createdAt'] ?? '') as String,
      updatedAt: (json['updatedAt'] ?? '') as String,
    );
  }

  Appointment copyWith({
    String? status,
    String? prescriptionKey,
    String? prescriptionFileName,
    String? prescriptionContentType,
    int? prescriptionSize,
    String? updatedAt,
  }) {
    return Appointment(
      appointmentId: appointmentId,
      patientId: patientId,
      patientName: patientName,
      doctorId: doctorId,
      doctorName: doctorName,
      specialty: specialty,
      fee: fee,
      bookingFee: bookingFee,
      totalAmount: totalAmount,
      paymentMethod: paymentMethod,
      paymentStatus: paymentStatus,
      date: date,
      slot: slot,
      reason: reason,
      status: status ?? this.status,
      prescriptionKey: prescriptionKey ?? this.prescriptionKey,
      prescriptionFileName: prescriptionFileName ?? this.prescriptionFileName,
      prescriptionContentType: prescriptionContentType ?? this.prescriptionContentType,
      prescriptionSize: prescriptionSize ?? this.prescriptionSize,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }
}

class PaginatedResult<T> {
  final List<T> items;
  final int? total;
  final String? nextToken;

  const PaginatedResult({
    required this.items,
    required this.total,
    required this.nextToken,
  });
}

class PrescriptionDownload {
  final String downloadUrl;
  final String fileName;
  final String contentType;
  final int sizeBytes;

  const PrescriptionDownload({
    required this.downloadUrl,
    required this.fileName,
    required this.contentType,
    required this.sizeBytes,
  });
}

class PendingAttachment {
  final String fileName;
  final String contentType;
  final List<int> bytes;

  const PendingAttachment({
    required this.fileName,
    required this.contentType,
    required this.bytes,
  });

  int get sizeBytes => bytes.length;
}
