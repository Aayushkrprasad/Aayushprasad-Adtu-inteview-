import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../config/api_config.dart';
import '../models/carebook_models.dart';

const int kMaxUploadBytes = 2 * 1024 * 1024; // 2 MB
const Set<String> kAllowedMimeTypes = {'application/pdf', 'image/jpeg'};

abstract class CareBookApiClient {
  bool get isDemoMode;
  String get modeLabel;

  Future<UserSession> login({required String email, required String password});

  Future<UserSession> register({
    required String name,
    required String email,
    required String phone,
    required String password,
  });

  Future<UserSession> googleLogin({
    required String email,
    required String name,
    String? idToken,
  });

  Future<PaginatedResult<Doctor>> listDoctors({
    String query = '',
    String specialty = 'All',
    int limit = 10,
    String? nextToken,
  });

  Future<List<DoctorSlot>> listDoctorSlots({
    required String doctorId,
    required String date,
  });

  Future<Appointment> createAppointment({
    required UserSession session,
    required String doctorId,
    required String date,
    required String slot,
    required String reason,
    required String idempotencyKey,
    String paymentMethod = 'CASH_AT_CLINIC',
  });

  Future<PaginatedResult<Appointment>> listAppointments({
    required UserSession session,
    String filter = 'all',
    int limit = 10,
    String? nextToken,
  });

  Future<Appointment> updateAppointmentStatus({
    required UserSession session,
    required String appointmentId,
    required String status,
  });

  Future<void> uploadPrescription({
    required UserSession session,
    required String appointmentId,
    required String fileName,
    required String contentType,
    required List<int> bytes,
  });

  Future<PrescriptionDownload> getPrescription({
    required UserSession session,
    required String appointmentId,
  });
}

class CareBookRepository implements CareBookApiClient {
  final ApiConfig config;
  final HttpCareBookApi _httpApi;
  final DemoCareBookApi _demoApi;

  CareBookRepository({
    required this.config,
    http.Client? httpClient,
    DemoCareBookApi? demoApi,
  })  : _httpApi = HttpCareBookApi(config: config, client: httpClient),
        _demoApi = demoApi ?? DemoCareBookApi();

  CareBookApiClient get _active => config.useDemoMode ? _demoApi : _httpApi;

  @override
  bool get isDemoMode => config.useDemoMode;

  @override
  String get modeLabel => config.modeLabel;

  @override
  Future<UserSession> login({required String email, required String password}) =>
      _active.login(email: email, password: password);

  @override
  Future<UserSession> register({
    required String name,
    required String email,
    required String phone,
    required String password,
  }) =>
      _active.register(name: name, email: email, phone: phone, password: password);

  @override
  Future<UserSession> googleLogin({
    required String email,
    required String name,
    String? idToken,
  }) =>
      _active.googleLogin(email: email, name: name, idToken: idToken);

  @override
  Future<PaginatedResult<Doctor>> listDoctors({
    String query = '',
    String specialty = 'All',
    int limit = 10,
    String? nextToken,
  }) =>
      _active.listDoctors(
        query: query,
        specialty: specialty,
        limit: limit,
        nextToken: nextToken,
      );

  @override
  Future<List<DoctorSlot>> listDoctorSlots({
    required String doctorId,
    required String date,
  }) =>
      _active.listDoctorSlots(doctorId: doctorId, date: date);

  @override
  Future<Appointment> createAppointment({
    required UserSession session,
    required String doctorId,
    required String date,
    required String slot,
    required String reason,
    required String idempotencyKey,
    String paymentMethod = 'CASH_AT_CLINIC',
  }) =>
      _active.createAppointment(
        session: session,
        doctorId: doctorId,
        date: date,
        slot: slot,
        reason: reason,
        idempotencyKey: idempotencyKey,
        paymentMethod: paymentMethod,
      );

  @override
  Future<PaginatedResult<Appointment>> listAppointments({
    required UserSession session,
    String filter = 'all',
    int limit = 10,
    String? nextToken,
  }) =>
      _active.listAppointments(
        session: session,
        filter: filter,
        limit: limit,
        nextToken: nextToken,
      );

  @override
  Future<Appointment> updateAppointmentStatus({
    required UserSession session,
    required String appointmentId,
    required String status,
  }) =>
      _active.updateAppointmentStatus(
        session: session,
        appointmentId: appointmentId,
        status: status,
      );

  @override
  Future<void> uploadPrescription({
    required UserSession session,
    required String appointmentId,
    required String fileName,
    required String contentType,
    required List<int> bytes,
  }) =>
      _active.uploadPrescription(
        session: session,
        appointmentId: appointmentId,
        fileName: fileName,
        contentType: contentType,
        bytes: bytes,
      );

  @override
  Future<PrescriptionDownload> getPrescription({
    required UserSession session,
    required String appointmentId,
  }) =>
      _active.getPrescription(session: session, appointmentId: appointmentId);
}

class HttpCareBookApi implements CareBookApiClient {
  final ApiConfig config;
  final http.Client _client;
  static const Duration _timeout = Duration(seconds: 12);

  HttpCareBookApi({required this.config, http.Client? client})
      : _client = client ?? http.Client();

  @override
  bool get isDemoMode => false;

  @override
  String get modeLabel => 'LIVE API';

  Uri _uri(String path, [Map<String, String>? query]) {
    final base = config.normalizedBaseUrl;
    if (base.isEmpty) {
      throw const ApiException(
        400,
        'API URL is empty. Switch to Demo Mode or enter your AWS / local server URL.',
      );
    }
    final uri = Uri.parse('$base$path');
    if (query == null || query.isEmpty) return uri;
    return uri.replace(queryParameters: query);
  }

  Future<Map<String, dynamic>> _sendJson(
    String method,
    Uri uri, {
    String? token,
    Map<String, String>? extraHeaders,
    Object? body,
  }) async {
    final headers = <String, String>{
      'Content-Type': 'application/json',
      if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
      ...?extraHeaders,
    };

    late http.Response resp;
    try {
      final encoded = body == null ? null : jsonEncode(body);
      switch (method) {
        case 'GET':
          resp = await _client.get(uri, headers: headers).timeout(_timeout);
          break;
        case 'POST':
          resp = await _client.post(uri, headers: headers, body: encoded).timeout(_timeout);
          break;
        case 'PATCH':
          resp = await _client.patch(uri, headers: headers, body: encoded).timeout(_timeout);
          break;
        case 'DELETE':
          resp = await _client.delete(uri, headers: headers).timeout(_timeout);
          break;
        default:
          throw ApiException(500, 'Unsupported HTTP method $method');
      }
    } on TimeoutException {
      throw const ApiException(408, 'Request timed out. Check your API server or network.');
    } catch (e) {
      if (e is ApiException) rethrow;
      throw ApiException(503, 'Network error: $e');
    }

    final decoded = resp.body.isEmpty ? <String, dynamic>{} : jsonDecode(resp.body);
    if (resp.statusCode >= 200 && resp.statusCode < 300) {
      return Map<String, dynamic>.from(decoded as Map);
    }
    final msg = (decoded is Map && decoded['message'] != null)
        ? decoded['message'].toString()
        : 'Request failed (${resp.statusCode})';
    throw ApiException(resp.statusCode, msg);
  }

  @override
  Future<UserSession> login({required String email, required String password}) async {
    final data = await _sendJson(
      'POST',
      _uri('/auth/login'),
      body: {'email': email.trim(), 'password': password},
    );
    return UserSession.fromLoginJson(data);
  }

  @override
  Future<UserSession> register({
    required String name,
    required String email,
    required String phone,
    required String password,
  }) async {
    final data = await _sendJson(
      'POST',
      _uri('/auth/register'),
      body: {
        'name': name.trim(),
        'email': email.trim(),
        'phone': phone.trim(),
        'password': password,
      },
    );
    return UserSession.fromLoginJson(data);
  }

  @override
  Future<UserSession> googleLogin({
    required String email,
    required String name,
    String? idToken,
  }) async {
    final data = await _sendJson(
      'POST',
      _uri('/auth/google'),
      body: {
        'email': email.trim(),
        'name': name.trim(),
        if (idToken != null && idToken.isNotEmpty) 'idToken': idToken,
      },
    );
    return UserSession.fromLoginJson(data);
  }

  @override
  Future<PaginatedResult<Doctor>> listDoctors({
    String query = '',
    String specialty = 'All',
    int limit = 10,
    String? nextToken,
  }) async {
    final params = <String, String>{
      'limit': '$limit',
      if (query.trim().isNotEmpty) 'q': query.trim(),
      if (specialty != 'All') 'specialty': specialty,
      if (nextToken != null && nextToken.isNotEmpty) 'nextToken': nextToken,
    };
    final data = await _sendJson('GET', _uri('/doctors', params));
    final rawItems = (data['items'] as List? ?? []);
    return PaginatedResult<Doctor>(
      items: rawItems.map((e) => Doctor.fromJson(Map<String, dynamic>.from(e as Map))).toList(),
      total: (data['total'] as num?)?.toInt(),
      nextToken: data['nextToken'] as String?,
    );
  }

  @override
  Future<List<DoctorSlot>> listDoctorSlots({
    required String doctorId,
    required String date,
  }) async {
    final data = await _sendJson('GET', _uri('/doctors/$doctorId/slots', {'date': date}));
    final rawItems = (data['items'] as List? ?? []);
    return rawItems.map((e) => DoctorSlot.fromJson(Map<String, dynamic>.from(e as Map))).toList();
  }

  @override
  Future<Appointment> createAppointment({
    required UserSession session,
    required String doctorId,
    required String date,
    required String slot,
    required String reason,
    required String idempotencyKey,
    String paymentMethod = 'CASH_AT_CLINIC',
  }) async {
    final data = await _sendJson(
      'POST',
      _uri('/appointments'),
      token: session.token,
      extraHeaders: {'Idempotency-Key': idempotencyKey},
      body: {
        'doctorId': doctorId,
        'date': date,
        'slot': slot,
        'reason': reason.trim(),
        'paymentMethod': paymentMethod,
        'idempotencyKey': idempotencyKey,
      },
    );
    return Appointment.fromJson(data);
  }

  @override
  Future<PaginatedResult<Appointment>> listAppointments({
    required UserSession session,
    String filter = 'all',
    int limit = 10,
    String? nextToken,
  }) async {
    final path = session.isDoctor ? '/appointments/doctor' : '/appointments/mine';
    final params = <String, String>{
      'limit': '$limit',
      'filter': filter,
      if (nextToken != null && nextToken.isNotEmpty) 'nextToken': nextToken,
    };
    final data = await _sendJson('GET', _uri(path, params), token: session.token);
    final rawItems = (data['items'] as List? ?? []);
    return PaginatedResult<Appointment>(
      items: rawItems
          .map((e) => Appointment.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList(),
      total: (data['total'] as num?)?.toInt(),
      nextToken: data['nextToken'] as String?,
    );
  }

  @override
  Future<Appointment> updateAppointmentStatus({
    required UserSession session,
    required String appointmentId,
    required String status,
  }) async {
    final data = await _sendJson(
      'PATCH',
      _uri('/appointments/$appointmentId/status'),
      token: session.token,
      body: {'status': status},
    );
    return Appointment.fromJson(data);
  }

  @override
  Future<void> uploadPrescription({
    required UserSession session,
    required String appointmentId,
    required String fileName,
    required String contentType,
    required List<int> bytes,
  }) async {
    final presign = await _sendJson(
      'POST',
      _uri('/appointments/$appointmentId/prescription-upload-url'),
      token: session.token,
      body: {
        'fileName': fileName,
        'contentType': contentType,
        'fileSize': bytes.length,
      },
    );
    final uploadUrl = presign['uploadUrl'] as String;
    final putResp = await _client
        .put(
          Uri.parse(uploadUrl),
          headers: {'Content-Type': contentType},
          body: Uint8List.fromList(bytes),
        )
        .timeout(_timeout);
    if (putResp.statusCode < 200 || putResp.statusCode >= 300) {
      throw ApiException(putResp.statusCode, 'S3 upload failed (${putResp.statusCode})');
    }
  }

  @override
  Future<PrescriptionDownload> getPrescription({
    required UserSession session,
    required String appointmentId,
  }) async {
    final data = await _sendJson(
      'GET',
      _uri('/appointments/$appointmentId/prescription'),
      token: session.token,
    );
    return PrescriptionDownload(
      downloadUrl: (data['downloadUrl'] ?? '') as String,
      fileName: (data['fileName'] ?? 'document') as String,
      contentType: (data['contentType'] ?? 'application/pdf') as String,
      sizeBytes: (data['sizeBytes'] as num?)?.toInt() ?? 0,
    );
  }
}

/// Clearly labeled local Demo Mode simulator mirroring the 200 doctors + 5 backend traps.
class DemoCareBookApi implements CareBookApiClient {
  static const List<String> _specialties = [
    'General Physician',
    'Cardiologist',
    'Dermatologist',
    'Orthopedic',
    'Pediatrician',
  ];
  static const List<String> _firstNames = [
    'Ananya', 'Rohan', 'Priya', 'Kabir', 'Meera', 'Arjun', 'Sneha', 'Vikram',
    'Neha', 'Aditya', 'Kavya', 'Siddharth', 'Riya', 'Karan', 'Pooja', 'Dev',
    'Ishita', 'Nikhil', 'Divya', 'Rahul',
  ];
  static const List<String> _lastNames = [
    'Sharma', 'Mehta', 'Das', 'Singh', 'Kapoor', 'Verma', 'Nair', 'Iyer',
    'Patel', 'Reddy', 'Joshi', 'Kulkarni', 'Gupta', 'Rao', 'Malhotra',
  ];
  static const List<String> _clinics = [
    'GS Road, Guwahati, Assam',
    'Zoo Road, Guwahati, Assam',
    'Six Mile, Guwahati, Assam',
    'Beltola, Guwahati, Assam',
    'Panbazar, Guwahati, Assam',
  ];
  static const List<String> _slotLabels = [
    '09:00 AM',
    '10:30 AM',
    '12:00 PM',
    '02:00 PM',
    '03:30 PM',
    '05:00 PM',
  ];

  late final List<Doctor> _doctors = _generateDoctors();
  final Map<String, DoctorSlot> _slots = {};
  final List<Appointment> _appointments = [];
  final Map<String, Appointment> _idempotency = {};
  final Map<String, String> _idempotencyPayloads = {};
  final Map<String, (UserSession session, String password)> _registeredUsers = {};

  DemoCareBookApi() {
    _seedInitialDemoAppointment();
  }

  @override
  bool get isDemoMode => true;

  @override
  String get modeLabel => 'DEMO MODE (Local)';

  List<Doctor> _generateDoctors() {
    final featured = <Doctor>[
      const Doctor(
        doctorId: 'doc-001',
        name: 'Dr. Ananya Sharma',
        specialty: 'General Physician',
        qualification: 'MBBS, MD (General Medicine)',
        experienceYears: 8,
        experienceLabel: '8 years experience',
        fee: 500,
        rating: '4.9',
        reviewsCount: 142,
        patientsCount: '320+',
        clinicName: 'CareBook City Clinic',
        clinicAddress: 'GS Road, Guwahati, Assam',
        initials: 'AS',
        bio: 'Preventive care, fever, respiratory & chronic wellness consultations.',
      ),
      const Doctor(
        doctorId: 'doc-002',
        name: 'Dr. Rohan Mehta',
        specialty: 'Cardiologist',
        qualification: 'MBBS, DM (Cardiology)',
        experienceYears: 12,
        experienceLabel: '12 years experience',
        fee: 900,
        rating: '4.8',
        reviewsCount: 198,
        patientsCount: '480+',
        clinicName: 'HeartCare Specialty Center',
        clinicAddress: 'Zoo Road, Guwahati, Assam',
        initials: 'RM',
        bio: 'Hypertension, ECG review, lipid management & heart health.',
      ),
      const Doctor(
        doctorId: 'doc-003',
        name: 'Dr. Priya Das',
        specialty: 'Dermatologist',
        qualification: 'MBBS, MD (Dermatology)',
        experienceYears: 6,
        experienceLabel: '6 years experience',
        fee: 700,
        rating: '4.9',
        reviewsCount: 115,
        patientsCount: '260+',
        clinicName: 'ClearSkin Dermatology',
        clinicAddress: 'Six Mile, Guwahati, Assam',
        initials: 'PD',
        bio: 'Clinical dermatology, allergies, acne & skin barrier care.',
      ),
      const Doctor(
        doctorId: 'doc-004',
        name: 'Dr. Kabir Singh',
        specialty: 'Orthopedic',
        qualification: 'MBBS, MS (Orthopedics)',
        experienceYears: 10,
        experienceLabel: '10 years experience',
        fee: 800,
        rating: '4.7',
        reviewsCount: 164,
        patientsCount: '390+',
        clinicName: 'OrthoPlus Joint Care',
        clinicAddress: 'Panbazar, Guwahati, Assam',
        initials: 'KS',
        bio: 'Joint pain, sports injuries, spine & fracture follow-up.',
      ),
    ];

    final list = List<Doctor>.from(featured);
    for (int i = 5; i <= 200; i++) {
      final first = _firstNames[(i - 1) % _firstNames.length];
      final last = _lastNames[((i - 1) ~/ 3) % _lastNames.length];
      final spec = _specialties[(i - 1) % _specialties.length];
      final exp = 4 + ((i * 3) % 16);
      final fee = 450 + ((i % 7) * 100);
      final rating = (4.5 + ((i % 5) * 0.1)).toStringAsFixed(1);
      final name = 'Dr. $first $last';
      list.add(
        Doctor(
          doctorId: 'doc-${i.toString().padLeft(3, '0')}',
          name: name,
          specialty: spec,
          qualification: 'MBBS, MD ($spec)',
          experienceYears: exp,
          experienceLabel: '$exp years experience',
          fee: fee,
          rating: rating,
          reviewsCount: 40 + ((i * 7) % 160),
          patientsCount: '${120 + ((i * 11) % 380)}+',
          clinicName: 'CareBook Partner Clinic',
          clinicAddress: _clinics[(i - 1) % _clinics.length],
          initials: '${first[0]}${last[0]}',
          bio: 'Senior $spec offering evidence-based video & clinic consultations.',
        ),
      );
    }
    return list;
  }

  void _seedInitialDemoAppointment() {
    final tomorrow = DateTime.now().add(const Duration(days: 1)).toIso8601String().substring(0, 10);
    final slotKey = 'doc-001#$tomorrow#10:30 AM';
    _slots[slotKey] = DoctorSlot(
      slotId: slotKey,
      slot: '10:30 AM',
      availableCount: 0,
      available: false,
      booked: true,
    );
    _appointments.add(
      Appointment(
        appointmentId: 'CB-100001',
        patientId: 'pat-002',
        patientName: 'Neha Verma',
        doctorId: 'doc-001',
        doctorName: 'Dr. Ananya Sharma',
        specialty: 'General Physician',
        fee: 500,
        date: tomorrow,
        slot: '10:30 AM',
        reason: 'Seasonal allergy checkup',
        status: 'BOOKED',
        createdAt: DateTime.now().toIso8601String(),
        updatedAt: DateTime.now().toIso8601String(),
      ),
    );
  }

  @override
  Future<UserSession> register({
    required String name,
    required String email,
    required String phone,
    required String password,
  }) async {
    final normalized = email.trim().toLowerCase();
    if (name.trim().length < 2) {
      throw const ApiException(400, 'Full name must be at least 2 characters');
    }
    if (!normalized.contains('@')) {
      throw const ApiException(400, 'Valid email is required');
    }
    if (phone.trim().length < 8) {
      throw const ApiException(400, 'Valid phone number is required');
    }
    if (password.length < 6) {
      throw const ApiException(400, 'Password must be at least 6 characters');
    }
    if (_registeredUsers.containsKey(normalized) ||
        normalized == 'patient01@carebook.com' ||
        normalized == 'patient02@carebook.com' ||
        normalized.startsWith('doctor')) {
      throw const ApiException(409, 'Email is already registered');
    }
    final userId = 'pat-${100 + _registeredUsers.length + 1}';
    final session = UserSession(
      token: 'demo-$userId',
      userId: userId,
      email: normalized,
      name: name.trim(),
      phone: phone.trim(),
      role: 'patient',
      doctorId: null,
      authMode: 'local-demo',
    );
    _registeredUsers[normalized] = (session, password);
    return session;
  }

  @override
  Future<UserSession> googleLogin({
    required String email,
    required String name,
    String? idToken,
  }) async {
    final normalized = email.trim().toLowerCase();
    if (!normalized.contains('@')) {
      throw const ApiException(400, 'Valid Google email is required');
    }
    final existing = _registeredUsers[normalized];
    if (existing != null) return existing.$1;

    final userId = 'pat-g-${100 + _registeredUsers.length + 1}';
    final session = UserSession(
      token: 'demo-google-$userId',
      userId: userId,
      email: normalized,
      name: name.trim().isEmpty ? normalized.split('@').first : name.trim(),
      role: 'patient',
      doctorId: null,
      authMode: 'demo-google',
    );
    _registeredUsers[normalized] = (session, 'google-oauth-demo');
    return session;
  }

  @override
  Future<UserSession> login({required String email, required String password}) async {
    final normalized = email.trim().toLowerCase();
    final registered = _registeredUsers[normalized];
    if (registered != null) {
      if (registered.$2 != password) {
        throw const ApiException(401, 'Invalid email or password');
      }
      return registered.$1;
    }

    if (password != 'CareBook@123') {
      throw const ApiException(401, 'Invalid email or password (use CareBook@123)');
    }
    if (normalized == 'patient01@carebook.com') {
      return const UserSession(
        token: 'demo-pat-001',
        userId: 'pat-001',
        email: 'patient01@carebook.com',
        name: 'Aarav Patel',
        phone: '+91 9876543210',
        role: 'patient',
        doctorId: null,
        authMode: 'local-demo',
      );
    }
    if (normalized == 'patient02@carebook.com') {
      return const UserSession(
        token: 'demo-pat-002',
        userId: 'pat-002',
        email: 'patient02@carebook.com',
        name: 'Neha Verma',
        phone: '+91 9876543211',
        role: 'patient',
        doctorId: null,
        authMode: 'local-demo',
      );
    }
    if (normalized == 'doctor01@carebook.com') {
      return const UserSession(
        token: 'demo-doc-001',
        userId: 'usr-doc-001',
        email: 'doctor01@carebook.com',
        name: 'Dr. Ananya Sharma',
        phone: '+91 9876500001',
        role: 'doctor',
        doctorId: 'doc-001',
        authMode: 'local-demo',
      );
    }
    if (normalized == 'doctor02@carebook.com') {
      return const UserSession(
        token: 'demo-doc-002',
        userId: 'usr-doc-002',
        email: 'doctor02@carebook.com',
        name: 'Dr. Rohan Mehta',
        phone: '+91 9876500002',
        role: 'doctor',
        doctorId: 'doc-002',
        authMode: 'local-demo',
      );
    }
    throw const ApiException(401, 'Unknown demo email');
  }

  @override
  Future<PaginatedResult<Doctor>> listDoctors({
    String query = '',
    String specialty = 'All',
    int limit = 10,
    String? nextToken,
  }) async {
    final q = query.trim().toLowerCase();
    final filtered = _doctors.where((d) {
      final matchesSpec = specialty == 'All' || d.specialty == specialty;
      final matchesQ =
          q.isEmpty ||
          '${d.name} ${d.specialty} ${d.clinicAddress} ${d.bio}'.toLowerCase().contains(q);
      return matchesSpec && matchesQ;
    }).toList();

    final offset = int.tryParse(nextToken ?? '0') ?? 0;
    final slice = filtered.skip(offset).take(limit).toList();
    final nextOffset = offset + slice.length;
    return PaginatedResult<Doctor>(
      items: slice,
      total: filtered.length,
      nextToken: nextOffset < filtered.length ? '$nextOffset' : null,
    );
  }

  @override
  Future<List<DoctorSlot>> listDoctorSlots({
    required String doctorId,
    required String date,
  }) async {
    return _slotLabels.map((label) {
      final key = '$doctorId#$date#$label';
      return _slots[key] ??
          DoctorSlot(
            slotId: key,
            slot: label,
            availableCount: 1,
            available: true,
            booked: false,
          );
    }).toList();
  }

  @override
  Future<Appointment> createAppointment({
    required UserSession session,
    required String doctorId,
    required String date,
    required String slot,
    required String reason,
    required String idempotencyKey,
    String paymentMethod = 'CASH_AT_CLINIC',
  }) async {
    if (!session.isPatient) {
      throw const ApiException(403, 'Access Denied');
    }
    final today = DateTime.now().toIso8601String().substring(0, 10);
    if (date.compareTo(today) < 0) {
      throw const ApiException(400, 'Past dates are not allowed for booking');
    }
    if (reason.trim().length < 3) {
      throw const ApiException(400, 'Please enter at least 3 characters for reason');
    }

    final idemKey = '${session.userId}#$idempotencyKey';
    final payloadSig = '$doctorId|$date|$slot|${reason.trim()}';
    if (_idempotency.containsKey(idemKey)) {
      if (_idempotencyPayloads[idemKey] != payloadSig) {
        throw const ApiException(409, 'Idempotency-Key already used with different booking details');
      }
      return _idempotency[idemKey]!;
    }

    final slotKey = '$doctorId#$date#$slot';
    final currentSlot = _slots[slotKey] ??
        DoctorSlot(
          slotId: slotKey,
          slot: slot,
          availableCount: 1,
          available: true,
          booked: false,
        );

    if (!currentSlot.available || currentSlot.availableCount < 1) {
      throw const ApiException(409, 'Slot Not Available');
    }

    final doctor = _doctors.firstWhere((d) => d.doctorId == doctorId);
    final now = DateTime.now().toIso8601String();
    final appt = Appointment(
      appointmentId: 'CB-${(100000 + _appointments.length + 1)}',
      patientId: session.userId,
      patientName: session.name,
      doctorId: doctor.doctorId,
      doctorName: doctor.name,
      specialty: doctor.specialty,
      fee: doctor.fee,
      bookingFee: 0,
      totalAmount: doctor.fee,
      paymentMethod: paymentMethod,
      paymentStatus: paymentMethod == 'UPI_DEMO' ? 'PAID_DEMO' : 'PAY_AT_CLINIC',
      date: date,
      slot: slot,
      reason: reason.trim(),
      status: 'BOOKED',
      createdAt: now,
      updatedAt: now,
    );

    _slots[slotKey] = DoctorSlot(
      slotId: slotKey,
      slot: slot,
      availableCount: currentSlot.availableCount - 1,
      available: false,
      booked: true,
    );
    _appointments.insert(0, appt);
    _idempotency[idemKey] = appt;
    _idempotencyPayloads[idemKey] = payloadSig;
    return appt;
  }

  @override
  Future<PaginatedResult<Appointment>> listAppointments({
    required UserSession session,
    String filter = 'all',
    int limit = 10,
    String? nextToken,
  }) async {
    final scoped = _appointments.where((a) {
      if (session.isDoctor) return a.doctorId == session.doctorId;
      return a.patientId == session.userId;
    }).where((a) {
      if (filter == 'upcoming') return a.status == 'BOOKED' || a.status == 'CONFIRMED';
      if (filter == 'past') return a.status == 'COMPLETED' || a.status == 'CANCELLED';
      return true;
    }).toList();

    final offset = int.tryParse(nextToken ?? '0') ?? 0;
    final slice = scoped.skip(offset).take(limit).toList();
    final nextOffset = offset + slice.length;
    return PaginatedResult<Appointment>(
      items: slice,
      total: scoped.length,
      nextToken: nextOffset < scoped.length ? '$nextOffset' : null,
    );
  }

  @override
  Future<Appointment> updateAppointmentStatus({
    required UserSession session,
    required String appointmentId,
    required String status,
  }) async {
    final idx = _appointments.indexWhere((a) => a.appointmentId == appointmentId);
    if (idx < 0) throw const ApiException(404, 'Appointment not found');
    final appt = _appointments[idx];

    final isPatientOwner = session.isPatient && appt.patientId == session.userId;
    final isAssignedDoc = session.isDoctor && appt.doctorId == session.doctorId;
    if (!isPatientOwner && !isAssignedDoc) {
      throw const ApiException(403, 'Access Denied');
    }
    if (isPatientOwner && status != 'CANCELLED') {
      throw const ApiException(403, 'Access Denied');
    }

    const allowed = {
      'BOOKED': ['CONFIRMED', 'CANCELLED'],
      'CONFIRMED': ['COMPLETED', 'CANCELLED'],
      'COMPLETED': <String>[],
      'CANCELLED': <String>[],
    };
    if (!(allowed[appt.status] ?? []).contains(status)) {
      throw ApiException(409, 'Invalid status transition from ${appt.status} to $status');
    }

    final updated = appt.copyWith(status: status, updatedAt: DateTime.now().toIso8601String());
    _appointments[idx] = updated;

    if (status == 'CANCELLED') {
      final slotKey = '${appt.doctorId}#${appt.date}#${appt.slot}';
      _slots[slotKey] = DoctorSlot(
        slotId: slotKey,
        slot: appt.slot,
        availableCount: 1,
        available: true,
        booked: false,
      );
    }

    return updated;
  }

  @override
  Future<void> uploadPrescription({
    required UserSession session,
    required String appointmentId,
    required String fileName,
    required String contentType,
    required List<int> bytes,
  }) async {
    final normalizedType = contentType.toLowerCase();
    if (!kAllowedMimeTypes.contains(normalizedType)) {
      throw const ApiException(400, 'Only PDF and JPG files are allowed');
    }
    if (bytes.isEmpty || bytes.length > kMaxUploadBytes) {
      throw const ApiException(400, 'File size must be <= 2 MB');
    }
    final idx = _appointments.indexWhere((a) => a.appointmentId == appointmentId);
    if (idx < 0) throw const ApiException(404, 'Appointment not found');
    final appt = _appointments[idx];
    if (!appt.canAccessPrescription) {
      throw const ApiException(
        409,
        'Prescription upload is only allowed after appointment is CONFIRMED',
      );
    }
    _appointments[idx] = appt.copyWith(
      prescriptionKey: 'demo/prescriptions/$appointmentId/$fileName',
      prescriptionFileName: fileName,
      prescriptionContentType: normalizedType,
      prescriptionSize: bytes.length,
      updatedAt: DateTime.now().toIso8601String(),
    );
  }

  @override
  Future<PrescriptionDownload> getPrescription({
    required UserSession session,
    required String appointmentId,
  }) async {
    final idx = _appointments.indexWhere((a) => a.appointmentId == appointmentId);
    if (idx < 0) throw const ApiException(404, 'Appointment not found');
    final appt = _appointments[idx];
    if (!appt.canAccessPrescription) {
      throw const ApiException(409, 'Prescription is unavailable until appointment is CONFIRMED');
    }
    if (!appt.hasUploadedFile) {
      throw const ApiException(404, 'No prescription uploaded yet');
    }
    return PrescriptionDownload(
      downloadUrl: 'demo://${appt.prescriptionKey}',
      fileName: appt.prescriptionFileName ?? 'prescription.pdf',
      contentType: appt.prescriptionContentType ?? 'application/pdf',
      sizeBytes: appt.prescriptionSize ?? 0,
    );
  }
}
