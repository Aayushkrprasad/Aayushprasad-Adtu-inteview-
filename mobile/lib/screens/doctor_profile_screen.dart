import 'package:flutter/material.dart';

import '../models/carebook_models.dart';
import '../services/carebook_api.dart';
import '../theme/carebook_theme.dart';

class DoctorProfileScreen extends StatefulWidget {
  final CareBookRepository api;
  final Doctor doctor;
  final void Function(Doctor doctor, String date, String? slot) onProceedToBook;

  const DoctorProfileScreen({
    super.key,
    required this.api,
    required this.doctor,
    required this.onProceedToBook,
  });

  @override
  State<DoctorProfileScreen> createState() => _DoctorProfileScreenState();
}

class _DoctorProfileScreenState extends State<DoctorProfileScreen> {
  static const List<String> _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

  late final List<DateTime> _upcomingDays;
  late String _selectedDate;
  List<DoctorSlot> _slots = [];
  String? _selectedSlot;
  bool _loadingSlots = true;
  String? _slotNotice;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _upcomingDays = List.generate(
      5,
      (i) => DateTime(now.year, now.month, now.day).add(Duration(days: i + 1)),
    );
    _selectedDate = _upcomingDays.first.toIso8601String().substring(0, 10);
    _loadSlots();
  }

  Future<void> _loadSlots() async {
    setState(() {
      _loadingSlots = true;
      _slotNotice = null;
    });
    try {
      final list = await widget.api.listDoctorSlots(
        doctorId: widget.doctor.doctorId,
        date: _selectedDate,
      );
      if (!mounted) return;
      setState(() {
        _slots = list;
        if (_selectedSlot != null && !list.any((s) => s.slot == _selectedSlot && s.available)) {
          _selectedSlot = null;
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _slotNotice = e.toString());
    } finally {
      if (mounted) setState(() => _loadingSlots = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final doc = widget.doctor;
    return Scaffold(
      appBar: AppBar(title: const Text('Doctor Profile')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: CareBookColors.border),
              ),
              child: Column(
                children: [
                  Row(
                    children: [
                      CircleAvatar(
                        radius: 32,
                        backgroundColor: CareBookColors.primarySoft,
                        child: Text(
                          doc.initials,
                          style: const TextStyle(
                            color: CareBookColors.primary,
                            fontWeight: FontWeight.w900,
                            fontSize: 20,
                          ),
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              doc.name,
                              style: const TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w900,
                                color: CareBookColors.textPrimary,
                              ),
                            ),
                            Text(
                              '${doc.specialty} • ${doc.qualification}',
                              style: const TextStyle(
                                fontSize: 12,
                                color: CareBookColors.textMuted,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Row(
                              children: [
                                const Icon(Icons.star, size: 16, color: Colors.amber),
                                const SizedBox(width: 4),
                                Text(
                                  '${doc.rating} (${doc.reviewsCount} reviews)',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  const Divider(height: 1),
                  const SizedBox(height: 14),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceAround,
                    children: [
                      _StatPill(icon: Icons.groups_outlined, value: doc.patientsCount, label: 'Patients'),
                      _StatPill(
                          icon: Icons.work_history_outlined,
                          value: '${doc.experienceYears}+',
                          label: 'Years Exp.'),
                      _StatPill(icon: Icons.star_outline, value: doc.rating, label: 'Rating'),
                      _StatPill(
                          icon: Icons.chat_bubble_outline,
                          value: '${doc.reviewsCount}+',
                          label: 'Reviews'),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: CareBookColors.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'About Doctor',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: CareBookColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    doc.bio,
                    style: const TextStyle(fontSize: 13, color: CareBookColors.textMuted, height: 1.4),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      const Icon(Icons.local_hospital_outlined,
                          size: 16, color: CareBookColors.primary),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          '${doc.clinicName} • ${doc.clinicAddress}',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: CareBookColors.textPrimary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            const Text(
              'Schedule Date',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w800,
                color: CareBookColors.textPrimary,
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: _upcomingDays.map((dt) {
                final iso = dt.toIso8601String().substring(0, 10);
                final selected = _selectedDate == iso;
                final dayLabel = _weekdays[dt.weekday - 1];
                final dateNum = dt.day.toString().padLeft(2, '0');
                return Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 3),
                    child: InkWell(
                      onTap: () {
                        setState(() {
                          _selectedDate = iso;
                          _selectedSlot = null;
                        });
                        _loadSlots();
                      },
                      borderRadius: BorderRadius.circular(12),
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        decoration: BoxDecoration(
                          color: selected ? CareBookColors.primary : Colors.white,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: selected ? CareBookColors.primary : CareBookColors.border,
                          ),
                        ),
                        child: Column(
                          children: [
                            Text(
                              dayLabel,
                              style: TextStyle(
                                fontSize: 11,
                                color: selected ? Colors.white70 : CareBookColors.textMuted,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              dateNum,
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w900,
                                color: selected ? Colors.white : CareBookColors.textPrimary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
            const SizedBox(height: 16),
            const Text(
              'Select Time',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w800,
                color: CareBookColors.textPrimary,
              ),
            ),
            const SizedBox(height: 10),
            if (_loadingSlots)
              const Center(child: CircularProgressIndicator())
            else
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: _slots.map((s) {
                  final selected = _selectedSlot == s.slot;
                  return InkWell(
                    onTap: () {
                      if (!s.available) {
                        setState(() {
                          _selectedSlot = null;
                          _slotNotice = 'Slot Not Available';
                        });
                        return;
                      }
                      setState(() {
                        _slotNotice = null;
                        _selectedSlot = s.slot;
                      });
                    },
                    borderRadius: BorderRadius.circular(10),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
                      decoration: BoxDecoration(
                        color: !s.available
                            ? const Color(0xFFF3F4F6)
                            : selected
                                ? CareBookColors.primary
                                : Colors.white,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: selected ? CareBookColors.primary : CareBookColors.border,
                        ),
                      ),
                      child: Text(
                        s.available ? s.slot : '${s.slot} (Booked)',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: !s.available
                              ? CareBookColors.cancelledRed
                              : selected
                                  ? Colors.white
                                  : CareBookColors.textPrimary,
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
            if (_slotNotice != null) ...[
              const SizedBox(height: 10),
              Text(
                _slotNotice!,
                style: const TextStyle(
                  color: CareBookColors.cancelledRed,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
            const SizedBox(height: 22),
            SizedBox(
              height: 50,
              child: FilledButton(
                key: const Key('profile-book-cta'),
                style: FilledButton.styleFrom(
                  backgroundColor: CareBookColors.primary,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
                onPressed: () {
                  Navigator.pop(context);
                  widget.onProceedToBook(doc, _selectedDate, _selectedSlot);
                },
                child: Text(
                  'Book An Appointment • ₹${doc.fee}',
                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StatPill extends StatelessWidget {
  final IconData icon;
  final String value;
  final String label;

  const _StatPill({required this.icon, required this.value, required this.label});

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        CircleAvatar(
          radius: 18,
          backgroundColor: CareBookColors.primarySoft,
          child: Icon(icon, size: 18, color: CareBookColors.primary),
        ),
        const SizedBox(height: 6),
        Text(
          value,
          style: const TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w900,
            color: CareBookColors.textPrimary,
          ),
        ),
        Text(
          label,
          style: const TextStyle(fontSize: 11, color: CareBookColors.textMuted),
        ),
      ],
    );
  }
}
