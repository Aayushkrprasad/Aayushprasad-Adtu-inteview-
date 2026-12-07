import 'package:flutter/material.dart';

import '../models/carebook_models.dart';
import '../services/carebook_api.dart';
import '../services/document_picker.dart';
import '../theme/carebook_theme.dart';

class BookScreen extends StatefulWidget {
  final CareBookRepository api;
  final UserSession session;
  final Doctor? selectedDoctor;
  final String? initialDate;
  final String? initialSlot;
  final void Function(Appointment created, PendingAttachment? attachment) onBooked;

  const BookScreen({
    super.key,
    required this.api,
    required this.session,
    required this.selectedDoctor,
    this.initialDate,
    this.initialSlot,
    required this.onBooked,
  });

  @override
  State<BookScreen> createState() => _BookScreenState();
}

class _BookScreenState extends State<BookScreen> {
  late final TextEditingController _dateCtrl;
  final TextEditingController _reasonCtrl = TextEditingController();

  List<DoctorSlot> _slots = [];
  String? _selectedSlot;
  String _paymentMethod = 'CASH_AT_CLINIC';
  PendingAttachment? _attachment;
  bool _loadingSlots = false;
  bool _submitting = false;
  String? _error;
  String? _idempotencyKey;

  @override
  void initState() {
    super.initState();
    final tomorrow = DateTime.now().add(const Duration(days: 1)).toIso8601String().substring(0, 10);
    _dateCtrl = TextEditingController(text: widget.initialDate ?? tomorrow);
    _selectedSlot = widget.initialSlot;
    _resetIdempotencyKey();
    if (widget.selectedDoctor != null) {
      _loadSlots();
    }
  }

  @override
  void didUpdateWidget(covariant BookScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    final doctorChanged = oldWidget.selectedDoctor?.doctorId != widget.selectedDoctor?.doctorId;
    final prefillChanged =
        oldWidget.initialDate != widget.initialDate || oldWidget.initialSlot != widget.initialSlot;
    if (doctorChanged || prefillChanged) {
      if (widget.initialDate != null) {
        _dateCtrl.text = widget.initialDate!;
      }
      _selectedSlot = widget.initialSlot;
      _error = null;
      _resetIdempotencyKey();
      if (widget.selectedDoctor != null) {
        _loadSlots();
      }
    }
  }

  @override
  void dispose() {
    _dateCtrl.dispose();
    _reasonCtrl.dispose();
    super.dispose();
  }

  void _resetIdempotencyKey() {
    _idempotencyKey = 'idem-${DateTime.now().microsecondsSinceEpoch}';
  }

  bool _isPastDate(String dateStr) {
    final today = DateTime.now().toIso8601String().substring(0, 10);
    return dateStr.compareTo(today) < 0;
  }

  Future<void> _loadSlots() async {
    final doc = widget.selectedDoctor;
    if (doc == null) return;
    final date = _dateCtrl.text.trim();
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(date)) {
      setState(() => _error = 'Enter a valid date in YYYY-MM-DD format.');
      return;
    }
    if (_isPastDate(date)) {
      setState(() {
        _slots = [];
        _selectedSlot = null;
        _error = 'Past dates are not allowed.';
      });
      return;
    }

    setState(() {
      _loadingSlots = true;
      _error = null;
    });
    try {
      final list = await widget.api.listDoctorSlots(doctorId: doc.doctorId, date: date);
      if (!mounted) return;
      setState(() {
        _slots = list;
        if (_selectedSlot != null &&
            !list.any((s) => s.slot == _selectedSlot && s.available)) {
          _selectedSlot = null;
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loadingSlots = false);
    }
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final initial = DateTime.tryParse(_dateCtrl.text.trim()) ?? now.add(const Duration(days: 1));
    final picked = await showDatePicker(
      context: context,
      initialDate: initial.isBefore(now) ? now : initial,
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: now.add(const Duration(days: 60)),
    );
    if (picked != null) {
      _dateCtrl.text = picked.toIso8601String().substring(0, 10);
      _selectedSlot = null;
      _resetIdempotencyKey();
      await _loadSlots();
    }
  }

  Future<void> _pickAttachment() async {
    final (picked, errorMsg) = await pickValidatedDocument();
    if (!mounted) return;
    if (errorMsg != null) {
      setState(() => _error = errorMsg);
      return;
    }
    if (picked != null) {
      setState(() {
        _error = null;
        _attachment = picked;
      });
    }
  }

  Future<void> _showReceiptDialog(Appointment appt) async {
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: const Row(
          children: [
            Icon(Icons.check_circle, color: CareBookColors.confirmedGreen),
            SizedBox(width: 8),
            Text('Booking Confirmed!', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Appointment ID: ${appt.appointmentId}',
                style: const TextStyle(fontWeight: FontWeight.w800)),
            const SizedBox(height: 6),
            Text('Doctor: ${appt.doctorName}'),
            Text('Date & Time: ${appt.date} at ${appt.slot}'),
            Text('Total Amount: ₹${appt.totalAmount}'),
            Text(
              'Payment: ${appt.paymentMethod == 'UPI_DEMO' ? 'UPI / Card (Demo Paid)' : 'Pay at Clinic'}',
            ),
            const SizedBox(height: 8),
            const Text(
              'Status is BOOKED. Once the doctor confirms, prescription & ID proof upload unlocks.',
              style: TextStyle(fontSize: 11, color: CareBookColors.textMuted),
            ),
          ],
        ),
        actions: [
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: CareBookColors.primary),
            onPressed: () => Navigator.pop(ctx),
            child: const Text('View My Appointments'),
          ),
        ],
      ),
    );
  }

  Future<void> _submitBooking() async {
    final doc = widget.selectedDoctor;
    if (doc == null) return;
    if (!widget.session.isPatient) {
      setState(() => _error = 'Access Denied: Only patients can book appointments.');
      return;
    }

    final date = _dateCtrl.text.trim();
    if (_isPastDate(date)) {
      setState(() => _error = 'Past dates are not allowed.');
      return;
    }
    if (_selectedSlot == null) {
      setState(() => _error = 'Please select an available time slot.');
      return;
    }
    final reason = _reasonCtrl.text.trim();
    if (reason.length < 3) {
      setState(() => _error = 'Please enter a reason for your visit (min 3 characters).');
      return;
    }

    setState(() {
      _submitting = true;
      _error = null;
    });

    try {
      final appt = await widget.api.createAppointment(
        session: widget.session,
        doctorId: doc.doctorId,
        date: date,
        slot: _selectedSlot!,
        reason: reason,
        idempotencyKey: _idempotencyKey!,
        paymentMethod: _paymentMethod,
      );
      final attached = _attachment;
      if (!mounted) return;
      _reasonCtrl.clear();
      _selectedSlot = null;
      _attachment = null;
      _resetIdempotencyKey();
      setState(() => _submitting = false);
      await _loadSlots();
      if (!mounted) return;
      await _showReceiptDialog(appt);
      if (!mounted) return;
      widget.onBooked(appt, attached);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString());
      if (e.toString().contains('Slot Not Available')) {
        await _loadSlots();
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final doc = widget.selectedDoctor;
    if (doc == null) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'Select a doctor from the Doctors tab to book an appointment.',
            textAlign: TextAlign.center,
            style: TextStyle(color: CareBookColors.textMuted),
          ),
        ),
      );
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: CareBookColors.border),
            ),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 24,
                  backgroundColor: CareBookColors.primarySoft,
                  child: Text(
                    doc.initials,
                    style: const TextStyle(
                      color: CareBookColors.primary,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        doc.name,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w900,
                          color: CareBookColors.textPrimary,
                        ),
                      ),
                      Text(
                        '${doc.specialty} • ${doc.experienceYears} yrs',
                        style: const TextStyle(fontSize: 12, color: CareBookColors.textMuted),
                      ),
                      Row(
                        children: [
                          const Icon(Icons.star, size: 14, color: Colors.amber),
                          const SizedBox(width: 3),
                          Text('${doc.rating} (${doc.reviewsCount} reviews)',
                              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                        ],
                      ),
                    ],
                  ),
                ),
                Text(
                  '₹${doc.fee}',
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w900,
                    color: CareBookColors.primary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          const Text(
            'Select Date',
            style: TextStyle(
              fontWeight: FontWeight.w800,
              fontSize: 14,
              color: CareBookColors.textPrimary,
            ),
          ),
          const SizedBox(height: 6),
          TextField(
            key: const Key('booking-date-input'),
            controller: _dateCtrl,
            onSubmitted: (_) => _loadSlots(),
            decoration: InputDecoration(
              hintText: 'YYYY-MM-DD',
              prefixIcon: const Icon(Icons.calendar_today_outlined, size: 18),
              suffixIcon: IconButton(
                icon: const Icon(Icons.edit_calendar_outlined, color: CareBookColors.primary),
                onPressed: _pickDate,
              ),
            ),
          ),
          const SizedBox(height: 4),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'Past dates are not allowed',
                style: TextStyle(fontSize: 11, color: CareBookColors.textMuted),
              ),
              TextButton(
                onPressed: _loadSlots,
                child: const Text('Refresh Slots', style: TextStyle(fontSize: 12)),
              ),
            ],
          ),
          const SizedBox(height: 6),
          const Text(
            'Available Slots',
            style: TextStyle(
              fontWeight: FontWeight.w800,
              fontSize: 14,
              color: CareBookColors.textPrimary,
            ),
          ),
          const SizedBox(height: 8),
          if (_loadingSlots)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 16),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_slots.isEmpty)
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: CareBookColors.border),
              ),
              child: const Text(
                'No slots available for this date.',
                style: TextStyle(color: CareBookColors.textMuted, fontSize: 12),
              ),
            )
          else
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: _slots.map((s) {
                final selected = _selectedSlot == s.slot;
                return InkWell(
                  key: Key('slot-chip-${s.slot}'),
                  borderRadius: BorderRadius.circular(10),
                  onTap: () {
                    if (!s.available) {
                      setState(() {
                        _selectedSlot = null;
                        _error = 'Slot Not Available';
                      });
                      return;
                    }
                    setState(() {
                      _error = null;
                      _selectedSlot = s.slot;
                      _resetIdempotencyKey();
                    });
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    decoration: BoxDecoration(
                      color: !s.available
                          ? const Color(0xFFF3F4F6)
                          : selected
                              ? CareBookColors.primary
                              : Colors.white,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: !s.available
                            ? CareBookColors.border
                            : selected
                                ? CareBookColors.primary
                                : CareBookColors.border,
                      ),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          s.slot,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            color: !s.available
                                ? CareBookColors.textMuted
                                : selected
                                    ? Colors.white
                                    : CareBookColors.textPrimary,
                          ),
                        ),
                        if (!s.available)
                          const Text(
                            'Booked',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              color: CareBookColors.cancelledRed,
                            ),
                          ),
                      ],
                    ),
                  ),
                );
              }).toList(),
            ),
          const SizedBox(height: 16),
          const Text(
            'Reason for Visit',
            style: TextStyle(
              fontWeight: FontWeight.w800,
              fontSize: 14,
              color: CareBookColors.textPrimary,
            ),
          ),
          const SizedBox(height: 6),
          TextField(
            key: const Key('booking-reason-input'),
            controller: _reasonCtrl,
            maxLines: 3,
            decoration: const InputDecoration(
              hintText: 'Briefly describe your symptoms or visit reason...',
            ),
          ),
          const SizedBox(height: 14),
          const Text(
            'Attach ID Proof / Document (Optional)',
            style: TextStyle(
              fontWeight: FontWeight.w800,
              fontSize: 14,
              color: CareBookColors.textPrimary,
            ),
          ),
          const SizedBox(height: 6),
          OutlinedButton.icon(
            onPressed: _pickAttachment,
            style: OutlinedButton.styleFrom(
              backgroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 14),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            icon: const Icon(Icons.attach_file, size: 18),
            label: Text(
              _attachment == null
                  ? 'Choose File (PDF/JPG, ≤ 2MB)'
                  : '${_attachment!.fileName} (${(_attachment!.sizeBytes / 1024).toStringAsFixed(1)} KB) — uploads after CONFIRMED',
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: CareBookColors.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Payment Details',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 14,
                    color: CareBookColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('Consultation Fee', style: TextStyle(color: CareBookColors.textMuted)),
                    Text('₹${doc.fee}', style: const TextStyle(fontWeight: FontWeight.w700)),
                  ],
                ),
                const SizedBox(height: 4),
                const Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('Booking Fee', style: TextStyle(color: CareBookColors.textMuted)),
                    Text('₹0', style: TextStyle(fontWeight: FontWeight.w700)),
                  ],
                ),
                const Divider(height: 16),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('Total', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 15)),
                    Text(
                      '₹${doc.fee}',
                      style: const TextStyle(
                        fontWeight: FontWeight.w900,
                        fontSize: 16,
                        color: CareBookColors.primary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: ChoiceChip(
                        label: const Text('Cash at Clinic'),
                        selected: _paymentMethod == 'CASH_AT_CLINIC',
                        selectedColor: CareBookColors.primarySoft,
                        onSelected: (_) => setState(() => _paymentMethod = 'CASH_AT_CLINIC'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: ChoiceChip(
                        label: const Text('UPI / Card (Demo)'),
                        selected: _paymentMethod == 'UPI_DEMO',
                        selectedColor: CareBookColors.primarySoft,
                        onSelected: (_) => setState(() => _paymentMethod = 'UPI_DEMO'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: 12),
            Container(
              key: const Key('booking-error-box'),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: CareBookColors.cancelledSoft,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                _error!,
                style: const TextStyle(
                  color: CareBookColors.cancelledRed,
                  fontWeight: FontWeight.w700,
                  fontSize: 12,
                ),
              ),
            ),
          ],
          const SizedBox(height: 18),
          SizedBox(
            height: 48,
            child: FilledButton(
              key: const Key('confirm-booking-btn'),
              style: FilledButton.styleFrom(
                backgroundColor: CareBookColors.primary,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              onPressed: _submitting ? null : _submitBooking,
              child: _submitting
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                    )
                  : Text(
                      'Confirm & Pay · ₹${doc.fee}',
                      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                    ),
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            'Protected by Idempotency-Key & atomic slot reservation',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 11, color: CareBookColors.textMuted),
          ),
        ],
      ),
    );
  }
}
