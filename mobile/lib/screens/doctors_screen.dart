import 'dart:async';

import 'package:flutter/material.dart';

import '../models/carebook_models.dart';
import '../services/carebook_api.dart';
import '../theme/carebook_theme.dart';
import 'doctor_profile_screen.dart';

class DoctorsScreen extends StatefulWidget {
  final CareBookRepository api;
  final void Function(Doctor doctor, {String? initialDate, String? initialSlot}) onBookDoctor;

  const DoctorsScreen({
    super.key,
    required this.api,
    required this.onBookDoctor,
  });

  @override
  State<DoctorsScreen> createState() => _DoctorsScreenState();
}

class _DoctorsScreenState extends State<DoctorsScreen> {
  static const List<(String, String)> _specialtyChips = [
    ('All', 'All'),
    ('General Physician', 'General'),
    ('Cardiologist', 'Cardio'),
    ('Dermatologist', 'Derm'),
    ('Orthopedic', 'Ortho'),
    ('Pediatrician', 'Pediatric'),
  ];

  final TextEditingController _searchCtrl = TextEditingController();
  Timer? _debounce;

  String _specialty = 'All';
  int _pageIndex = 0;
  final List<String?> _tokenHistory = [null];
  List<Doctor> _doctors = [];
  int? _total;
  String? _nextToken;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadPage(resetHistory: true);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadPage({bool resetHistory = false}) async {
    if (resetHistory) {
      _pageIndex = 0;
      _tokenHistory
        ..clear()
        ..add(null);
    }

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final result = await widget.api.listDoctors(
        query: _searchCtrl.text,
        specialty: _specialty,
        limit: 10,
        nextToken: _tokenHistory[_pageIndex],
      );
      if (!mounted) return;
      setState(() {
        _doctors = result.items;
        _total = result.total;
        _nextToken = result.nextToken;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _onSearchChanged(String _) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 280), () {
      _loadPage(resetHistory: true);
    });
  }

  void _goNext() {
    if (_nextToken == null || _loading) return;
    if (_tokenHistory.length <= _pageIndex + 1) {
      _tokenHistory.add(_nextToken);
    }
    _pageIndex += 1;
    _loadPage();
  }

  void _goPrev() {
    if (_pageIndex == 0 || _loading) return;
    _pageIndex -= 1;
    _loadPage();
  }

  void _showDoctorProfile(Doctor doc) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => DoctorProfileScreen(
          api: widget.api,
          doctor: doc,
          onProceedToBook: (selectedDoc, date, slot) {
            widget.onBookDoctor(selectedDoc, initialDate: date, initialSlot: slot);
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final startIdx = _doctors.isEmpty ? 0 : (_pageIndex * 10) + 1;
    final endIdx = (_pageIndex * 10) + _doctors.length;
    final totalPages = _total == null ? null : ((_total! + 9) ~/ 10).clamp(1, 999);
    final summaryText = _total != null
        ? 'Showing $startIdx–$endIdx of $_total (Page ${_pageIndex + 1} / $totalPages)'
        : 'Showing $startIdx–$endIdx (Page ${_pageIndex + 1})';

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                key: const Key('doctor-search-input'),
                controller: _searchCtrl,
                onChanged: _onSearchChanged,
                decoration: InputDecoration(
                  hintText: 'Search doctor or specialty...',
                  prefixIcon: const Icon(Icons.search, color: CareBookColors.textMuted),
                  suffixIcon: _searchCtrl.text.isEmpty
                      ? null
                      : IconButton(
                          icon: const Icon(Icons.clear, size: 18),
                          onPressed: () {
                            _searchCtrl.clear();
                            _loadPage(resetHistory: true);
                          },
                        ),
                ),
              ),
              const SizedBox(height: 10),
              SizedBox(
                height: 36,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: _specialtyChips.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 8),
                  itemBuilder: (_, idx) {
                    final (value, label) = _specialtyChips[idx];
                    final selected = _specialty == value;
                    return ChoiceChip(
                      label: Text(label),
                      selected: selected,
                      selectedColor: CareBookColors.primary,
                      backgroundColor: Colors.white,
                      labelStyle: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: selected ? Colors.white : CareBookColors.textPrimary,
                      ),
                      side: BorderSide(
                        color: selected ? CareBookColors.primary : CareBookColors.border,
                      ),
                      onSelected: (_) {
                        setState(() => _specialty = value);
                        _loadPage(resetHistory: true);
                      },
                    );
                  },
                ),
              ),
              const SizedBox(height: 10),
              Text(
                summaryText,
                key: const Key('doctors-summary-label'),
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: CareBookColors.textMuted,
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _error != null
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.error_outline,
                                size: 40, color: CareBookColors.cancelledRed),
                            const SizedBox(height: 8),
                            Text(_error!, textAlign: TextAlign.center),
                            const SizedBox(height: 12),
                            OutlinedButton(
                              onPressed: () => _loadPage(),
                              child: const Text('Retry'),
                            ),
                          ],
                        ),
                      ),
                    )
                  : _doctors.isEmpty
                      ? const Center(
                          child: Text(
                            'No doctors match your search.',
                            style: TextStyle(color: CareBookColors.textMuted),
                          ),
                        )
                      : RefreshIndicator(
                          onRefresh: () => _loadPage(),
                          child: ListView.separated(
                            padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                            itemCount: _doctors.length,
                            separatorBuilder: (_, _) => const SizedBox(height: 10),
                            itemBuilder: (_, idx) {
                              final doc = _doctors[idx];
                              return InkWell(
                                onTap: () => _showDoctorProfile(doc),
                                borderRadius: BorderRadius.circular(16),
                                child: Container(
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
                                            Row(
                                              children: [
                                                Expanded(
                                                  child: Text(
                                                    doc.name,
                                                    style: const TextStyle(
                                                      fontSize: 15,
                                                      fontWeight: FontWeight.w800,
                                                      color: CareBookColors.textPrimary,
                                                    ),
                                                  ),
                                                ),
                                                const Icon(Icons.star,
                                                    size: 15, color: Colors.amber),
                                                const SizedBox(width: 2),
                                                Text(
                                                  doc.rating,
                                                  style: const TextStyle(
                                                    fontSize: 12,
                                                    fontWeight: FontWeight.w800,
                                                  ),
                                                ),
                                              ],
                                            ),
                                            const SizedBox(height: 2),
                                            Text(
                                              '${doc.specialty} • ${doc.experienceYears} yrs',
                                              style: const TextStyle(
                                                fontSize: 12,
                                                color: CareBookColors.textMuted,
                                              ),
                                            ),
                                            const SizedBox(height: 2),
                                            Text(
                                              '${doc.clinicAddress} • Available Today',
                                              style: const TextStyle(
                                                fontSize: 11,
                                                color: CareBookColors.confirmedGreen,
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                            const SizedBox(height: 8),
                                            Row(
                                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                              children: [
                                                Text(
                                                  '₹${doc.fee}',
                                                  style: const TextStyle(
                                                    fontSize: 16,
                                                    fontWeight: FontWeight.w900,
                                                    color: CareBookColors.textPrimary,
                                                  ),
                                                ),
                                                FilledButton(
                                                  key: Key('book-btn-${doc.doctorId}'),
                                                  style: FilledButton.styleFrom(
                                                    backgroundColor: CareBookColors.primary,
                                                    padding: const EdgeInsets.symmetric(
                                                      horizontal: 14,
                                                      vertical: 8,
                                                    ),
                                                    minimumSize: Size.zero,
                                                    shape: RoundedRectangleBorder(
                                                      borderRadius: BorderRadius.circular(10),
                                                    ),
                                                  ),
                                                  onPressed: () => widget.onBookDoctor(doc),
                                                  child: const Text(
                                                    'Book Now',
                                                    style: TextStyle(
                                                      fontSize: 12,
                                                      fontWeight: FontWeight.w700,
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          decoration: const BoxDecoration(
            color: Colors.white,
            border: Border(top: BorderSide(color: CareBookColors.border)),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              OutlinedButton.icon(
                key: const Key('doctors-prev-btn'),
                onPressed: _pageIndex > 0 && !_loading ? _goPrev : null,
                icon: const Icon(Icons.chevron_left, size: 18),
                label: const Text('Prev'),
              ),
              Text(
                totalPages != null
                    ? 'Page ${_pageIndex + 1} / $totalPages'
                    : 'Page ${_pageIndex + 1}',
                style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
              ),
              FilledButton.icon(
                key: const Key('doctors-next-btn'),
                style: FilledButton.styleFrom(backgroundColor: CareBookColors.primary),
                onPressed: _nextToken != null && !_loading ? _goNext : null,
                icon: const Icon(Icons.chevron_right, size: 18),
                label: const Text('Next'),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
