import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../app_state.dart';
import '../../models.dart';
import '../../widgets.dart';

class PostJobPage extends StatefulWidget {
  const PostJobPage({super.key});

  @override
  State<PostJobPage> createState() => _PostJobPageState();
}

class _PostJobPageState extends State<PostJobPage> {
  static const _total = 4;

  int _step = 1;
  Skill? _skill;
  int _count = 1;
  final _pay = TextEditingController();
  DateTime _date = today();
  TimeOfDay _time = const TimeOfDay(hour: 7, minute: 0);
  late final TextEditingController _address = TextEditingController(
    text: AppScope.read(context).businessAddress,
  );
  final _notes = TextEditingController();
  final Set<Facility> _facilities = {};

  @override
  void initState() {
    super.initState();
    _pay.addListener(() => setState(() {}));
    _address.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _pay.dispose();
    _address.dispose();
    _notes.dispose();
    super.dispose();
  }

  int get _payValue => int.tryParse(_pay.text) ?? 0;

  void _selectSkill(Skill s) {
    setState(() {
      _skill = s;
      final (lo, hi) = s.marketRate;
      _pay.text = '${((lo + hi) / 2 / 50).round() * 50}';
    });
  }

  bool get _canNext => switch (_step) {
    1 => _skill != null,
    2 => _payValue > 0,
    3 => _address.text.trim().isNotEmpty,
    _ => true,
  };

  void _next() {
    if (_step < _total) {
      setState(() => _step++);
      return;
    }
    context.app.postJob(
      skill: _skill!,
      count: _count,
      pay: _payValue,
      date: _date,
      start: _time,
      address: _address.text.trim(),
      facilities: _facilities,
      notes: _notes.text.trim(),
    );
    Navigator.of(context).pop(true);
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: today(),
      lastDate: today().add(const Duration(days: 60)),
    );
    if (picked != null) setState(() => _date = picked);
  }

  Future<void> _pickTime() async {
    final picked = await showTimePicker(context: context, initialTime: _time);
    if (picked != null) setState(() => _time = picked);
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: _step == 1,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) setState(() => _step--);
      },
      child: Scaffold(
        appBar: topBar(context, '➕ Post Job – Step $_step/$_total'),
        body: ScreenBody(
          bottom: BigButton(
            label: _step == _total ? '✔ POST JOB' : '${context.tr('next')} ➜',
            fontSize: _step == _total ? 20 : 17,
            padding: _step == _total ? 18 : 14,
            onPressed: _canNext ? _next : null,
          ),
          children: [
            StepBar(step: _step, total: _total),
            ...switch (_step) {
              1 => _chooseWork(),
              2 => _details(),
              3 => _location(),
              _ => _summary(),
            },
          ],
        ),
      ),
    );
  }

  List<Widget> _chooseWork() {
    final lang = context.app.language;
    return [
      const Center(
        child: Text(
          'What work is needed? 🔊',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
        ),
      ),
      TileGrid(
        columns: 3,
        spacing: 8,
        children: [
          for (final s in Skill.jobOptions)
            BigTile(
              emoji: s.emoji,
              label: s.label(lang),
              selected: _skill == s,
              onTap: () => _selectSkill(s),
            ),
        ],
      ),
    ];
  }

  List<Widget> _details() {
    final skill = _skill!;
    final (lo, hi) = skill.marketRate;
    final mid = ((lo + hi) / 2 / 50).round() * 50;
    final quick = {lo, mid, hi}.toList();
    final dateIsCustom = _date != today() && _date != tomorrow();
    final timeIsCustom =
        _time != const TimeOfDay(hour: 7, minute: 0) &&
        _time != const TimeOfDay(hour: 8, minute: 0);

    return [
      AppCard(
        children: [
          const Text(
            '👥 How many workers?',
            style: TextStyle(fontWeight: FontWeight.w800),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              BigButton(
                label: '−',
                fontSize: 26,
                padding: 4,
                onPressed: _count > 1 ? () => setState(() => _count--) : null,
              ),
              Text(
                '$_count',
                style: const TextStyle(
                  fontSize: 40,
                  fontWeight: FontWeight.w900,
                ),
              ),
              BigButton(
                label: '+',
                fontSize: 26,
                padding: 4,
                onPressed: _count < 50 ? () => setState(() => _count++) : null,
              ),
            ],
          ),
        ],
      ),
      AppCard(
        children: [
          const Text(
            '💵 Pay per day',
            style: TextStyle(fontWeight: FontWeight.w800),
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final amount in quick)
                Pill(
                  label: formatRupees(amount),
                  selected: _payValue == amount,
                  onTap: () => setState(() => _pay.text = '$amount'),
                ),
            ],
          ),
          TextField(
            controller: _pay,
            keyboardType: TextInputType.number,
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(5),
            ],
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
            decoration: const InputDecoration(
              prefixText: '₹ ',
              border: OutlineInputBorder(),
            ),
          ),
          SmallText(
            '💡 Market rate for ${skill.en}: ${formatRupees(lo)}–${formatRupees(hi)}',
          ),
        ],
      ),
      AppCard(
        children: [
          const Text('📅 When?', style: TextStyle(fontWeight: FontWeight.w800)),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              Pill(
                label: 'Today',
                selected: _date == today(),
                onTap: () => setState(() => _date = today()),
              ),
              Pill(
                label: 'Tomorrow',
                selected: _date == tomorrow(),
                onTap: () => setState(() => _date = tomorrow()),
              ),
              Pill(
                label: dateIsCustom ? '📆 ${dayLabel(_date)}' : '📆 Pick',
                selected: dateIsCustom,
                onTap: _pickDate,
              ),
            ],
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              Pill(
                label: '🕖 7 AM',
                selected: _time == const TimeOfDay(hour: 7, minute: 0),
                onTap: () =>
                    setState(() => _time = const TimeOfDay(hour: 7, minute: 0)),
              ),
              Pill(
                label: '🕗 8 AM',
                selected: _time == const TimeOfDay(hour: 8, minute: 0),
                onTap: () =>
                    setState(() => _time = const TimeOfDay(hour: 8, minute: 0)),
              ),
              Pill(
                label: timeIsCustom ? '⏰ ${formatTime(_time)}' : '⏰ Other',
                selected: timeIsCustom,
                onTap: _pickTime,
              ),
            ],
          ),
        ],
      ),
    ];
  }

  List<Widget> _location() {
    return [
      const MapPlaceholder(),
      AppCard(
        children: [
          const Text(
            '📍 Work location',
            style: TextStyle(fontWeight: FontWeight.w800),
          ),
          TextField(
            controller: _address,
            decoration: const InputDecoration(border: OutlineInputBorder()),
          ),
          const SizedBox(height: 4),
          const Text(
            'What do you give?',
            style: TextStyle(fontWeight: FontWeight.w800),
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final f in Facility.values)
                Pill(
                  label: '${f.emoji} ${f.label}',
                  selected: _facilities.contains(f),
                  onTap: () => setState(() {
                    if (!_facilities.add(f)) _facilities.remove(f);
                  }),
                ),
            ],
          ),
          Row(
            spacing: 10,
            children: [
              const VoiceButton(emoji: '🎤', size: 44),
              Expanded(
                child: TextField(
                  controller: _notes,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    hintText: 'Speak or type extra details (optional)',
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    ];
  }

  List<Widget> _summary() {
    final skill = _skill!;
    return [
      AppCard(
        color: const Color(0xFFEFF6FF),
        children: [
          const Text(
            '📋 Summary',
            style: TextStyle(fontWeight: FontWeight.w800),
          ),
          Text(
            '${skill.emoji} ${skill.en} ×$_count • ${formatRupees(_payValue)}/day',
          ),
          Text('📅 ${dayLabel(_date)} ${formatTime(_time)}'),
          Text('📍 ${_address.text.trim()}'),
          if (_facilities.isNotEmpty)
            Text(_facilities.map((f) => '${f.emoji} ${f.label}').join('  ')),
          if (_notes.text.trim().isNotEmpty) Text('📝 ${_notes.text.trim()}'),
        ],
      ),
    ];
  }
}
