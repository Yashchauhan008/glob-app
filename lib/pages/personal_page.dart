import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import '../api.dart';
import '../theme.dart';
import 'auth_page.dart';
import 'common.dart';
import 'shell.dart';
import 'workspaces_page.dart';

/// Your own space: nothing here belongs to a team and only you can see it.
/// Mirrors the web "Personal space" (overview, ideas, tasks, map) on the /personal API.
class PersonalPage extends StatefulWidget {
  const PersonalPage({super.key});
  @override
  State<PersonalPage> createState() => _PersonalPageState();
}

class _PersonalPageState extends State<PersonalPage> {
  int _i = 0;
  Map<String, dynamic>? _account;
  Map<String, dynamic> _counts = {};
  List<Map<String, dynamic>> _teams = [];
  String? _err;

  @override
  void initState() {
    super.initState();
    Api.setPersonal(true);
    _loadOverview();
  }

  Future<void> _loadOverview() async {
    try {
      final r = await Api.get('/personal/overview');
      List<Map<String, dynamic>> teams = _teams;
      try {
        teams = items(await Api.get('/teams'));
      } catch (_) {}
      if (!mounted) return;
      setState(() {
        _account = r is Map && r['account'] is Map ? Map<String, dynamic>.from(r['account'] as Map) : null;
        _counts = r is Map && r['counts'] is Map ? Map<String, dynamic>.from(r['counts'] as Map) : {};
        _teams = teams;
        _err = null;
      });
    } catch (e) {
      if (mounted) setState(() => _err = '$e');
    }
  }

  Future<void> _openTeam(Map<String, dynamic> t) async {
    await Api.setTeam('${t['id']}'); // also leaves personal mode
    try {
      await Api.put('/teams/${t['id']}/last', {});
    } catch (_) {}
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(MaterialPageRoute(builder: (_) => const Shell()), (_) => false);
  }

  Future<void> _workspaces() async {
    await Api.setPersonal(false);
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(MaterialPageRoute(builder: (_) => const WorkspacesPage()), (_) => false);
  }

  Future<void> _signOut() async {
    await Api.signOut();
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(MaterialPageRoute(builder: (_) => const AuthPage()), (_) => false);
  }

  static const _titles = ['Personal space', 'Ideas', 'Tasks', 'Map'];
  static const _icons = [Icons.home_outlined, Icons.lightbulb_outline, Icons.check_circle_outline, Icons.map_outlined];

  Widget _navItem(int k) {
    final sel = _i == k;
    return GestureDetector(
      onTap: () => setState(() => _i = k),
      behavior: HitTestBehavior.opaque,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOutCubic,
        width: 48,
        height: 48,
        decoration: BoxDecoration(color: sel ? context.ink : Colors.transparent, shape: BoxShape.circle),
        child: Icon(_icons[k], color: sel ? context.bg : context.muted),
      ),
    );
  }

  Widget _body() {
    switch (_i) {
      case 1:
        return _PersonalIdeas(onChanged: _loadOverview);
      case 2:
        return _PersonalTasks(onChanged: _loadOverview);
      case 3:
        return _PersonalMap(onChanged: _loadOverview);
      default:
        return _Overview(
          account: _account,
          counts: _counts,
          teams: _teams,
          err: _err,
          onRefresh: _loadOverview,
          onGo: (i) => setState(() => _i = i),
          onTeam: _openTeam,
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final me = Api.user;
    final name = '${_account?['name'] ?? me?['name'] ?? ''}';
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Stack(children: [
          Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
              child: Row(children: [
                Avatar(
                    id: '${me?['id'] ?? ''}',
                    name: name,
                    url: (_account?['avatar_url'] ?? me?['avatar_url']) as String?,
                    size: 48),
                const SizedBox(width: 12),
                Expanded(
                  child: Text.rich(
                      TextSpan(children: [
                        TextSpan(text: 'Hello, ', style: TextStyle(color: context.muted)),
                        TextSpan(text: name, style: const TextStyle(fontWeight: FontWeight.w800)),
                      ]),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 16)),
                ),
                const ThemeToggle(),
                const SizedBox(width: 8),
                RoundBtn(Icons.groups_outlined, onTap: _workspaces),
                const SizedBox(width: 8),
                RoundBtn(Icons.logout, onTap: _signOut),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 10),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(_titles[_i], style: const TextStyle(fontSize: 32, fontWeight: FontWeight.w800)),
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(bottom: 92),
                child: KeyedSubtree(key: ValueKey(_i), child: _body()),
              ),
            ),
          ]),
          Positioned(
            left: 24,
            right: 24,
            bottom: 14,
            child: Container(
              height: 64,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              decoration: BoxDecoration(
                color: context.cardBg,
                borderRadius: BorderRadius.circular(34),
                boxShadow: const [BoxShadow(color: Color(0x1F000000), blurRadius: 22, offset: Offset(0, 8))],
              ),
              child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                for (var k = 0; k < 4; k++) _navItem(k),
              ]),
            ),
          ),
        ]),
      ),
    );
  }
}

// ---------------------------------------------------------------- overview

class _Overview extends StatelessWidget {
  final Map<String, dynamic>? account;
  final Map<String, dynamic> counts;
  final List<Map<String, dynamic>> teams;
  final String? err;
  final Future<void> Function() onRefresh;
  final void Function(int) onGo;
  final void Function(Map<String, dynamic>) onTeam;
  const _Overview({
    required this.account,
    required this.counts,
    required this.teams,
    required this.err,
    required this.onRefresh,
    required this.onGo,
    required this.onTeam,
  });

  Widget _tile(BuildContext c, String label, dynamic n, IconData icon, Color color, int go) => Expanded(
        child: GestureDetector(
          onTap: () => onGo(go),
          child: Pastel(
            color: color,
            radius: 26,
            padding: const EdgeInsets.all(14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(icon, size: 20),
              const SizedBox(height: 10),
              Text('${n ?? 0}', style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800)),
              Text(label, style: const TextStyle(fontSize: 12)),
            ]),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final a = account;
    final last = a?['prev_login_at'];
    final logins = a?['login_count'];
    final due = (counts['tasks_due'] as num?)?.toInt() ?? 0;
    return RefreshIndicator(
      onRefresh: onRefresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 16),
        children: [
          if (err != null) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(err!)),
          GCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${a?['name'] ?? Api.user?['name'] ?? ''}', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
              const SizedBox(height: 2),
              Text('${a?['email'] ?? Api.user?['email'] ?? ''}', style: TextStyle(color: context.muted)),
              const SizedBox(height: 10),
              Text(last != null ? 'Last time ${whenOf(last)}' : 'First sign-in',
                  style: TextStyle(fontSize: 12, color: context.muted)),
              if (logins != null)
                Text('$logins ${logins == 1 ? 'sign-in' : 'sign-ins'}', style: TextStyle(fontSize: 12, color: context.muted)),
            ]),
          ),
          const SizedBox(height: 12),
          Row(children: [
            _tile(context, 'Ideas', counts['ideas'], Icons.lightbulb_outline, C.yellow, 1),
            const SizedBox(width: 10),
            _tile(context, due > 0 ? 'Open tasks · $due due' : 'Open tasks', counts['open_tasks'], Icons.check_circle_outline, C.coral, 2),
            const SizedBox(width: 10),
            _tile(context, 'Pins', counts['pins'], Icons.place_outlined, C.green, 3),
          ]),
          const SectionTitle('Your workspaces'),
          if (teams.isEmpty)
            GCard(child: Text('You are not in any workspace yet. This space is still yours.', style: TextStyle(color: context.muted))),
          for (final t in teams)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: GestureDetector(
                onTap: () => onTeam(t),
                child: GCard(
                  padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
                  child: Row(children: [
                    const Icon(Icons.groups),
                    const SizedBox(width: 12),
                    Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('${t['name']}', style: const TextStyle(fontWeight: FontWeight.w700)),
                      Text('${t['members'] ?? ''} members · ${t['role'] ?? ''}', style: TextStyle(fontSize: 12, color: context.muted)),
                    ])),
                    const Icon(Icons.chevron_right),
                  ]),
                ),
              ),
            ),
          const SizedBox(height: 80),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------- ideas

const _ideaStatuses = ['idea', 'planning', 'building', 'paused', 'dropped', 'shipped'];

Color _statusColor(String s) {
  switch (s) {
    case 'planning':
      return C.blue;
    case 'building':
      return C.lilac;
    case 'paused':
      return C.grey;
    case 'dropped':
      return C.coral;
    case 'shipped':
      return C.green;
    default:
      return C.yellow;
  }
}

class _PersonalIdeas extends StatefulWidget {
  final VoidCallback onChanged;
  const _PersonalIdeas({required this.onChanged});
  @override
  State<_PersonalIdeas> createState() => _PersonalIdeasState();
}

class _PersonalIdeasState extends State<_PersonalIdeas> {
  final _key = GlobalKey<AsyncListState>();
  String _status = 'all';

  void _reload() {
    _key.currentState?.reload();
    widget.onChanged();
  }

  Future<void> _edit([Map<String, dynamic>? idea]) async {
    final title = TextEditingController(text: '${idea?['title'] ?? ''}');
    final desc = TextEditingController(text: '${idea?['description'] ?? ''}');
    var status = '${idea?['status'] ?? 'idea'}';
    final res = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => Padding(
          padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MediaQuery.of(c).viewInsets.bottom),
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(idea == null ? 'New idea' : 'Edit idea', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
              const SizedBox(height: 10),
              TextField(controller: title, decoration: const InputDecoration(labelText: 'Title')),
              const SizedBox(height: 8),
              TextField(controller: desc, minLines: 2, maxLines: 6, decoration: const InputDecoration(labelText: 'Description')),
              const SizedBox(height: 12),
              Wrap(spacing: 8, runSpacing: 8, children: [
                for (final s in _ideaStatuses)
                  ChoiceChip(
                    label: Text(s[0].toUpperCase() + s.substring(1)),
                    selected: status == s,
                    onSelected: (_) => set(() => status = s),
                  ),
              ]),
              const SizedBox(height: 14),
              Row(children: [
                if (idea != null)
                  TextButton.icon(
                      onPressed: () => Navigator.pop(c, 'delete'),
                      icon: const Icon(Icons.delete_outline),
                      label: const Text('Delete')),
                const Spacer(),
                TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
                const SizedBox(width: 8),
                FilledButton(onPressed: () => Navigator.pop(c, 'save'), child: const Text('Save')),
              ]),
            ]),
          ),
        ),
      ),
    );
    if (res == null || !mounted) return;
    try {
      if (res == 'delete') {
        if (!await confirmDelete(context, '“${idea!['title']}”')) return;
        await Api.del('/personal/ideas/${idea['id']}');
      } else {
        if (title.text.trim().isEmpty) return;
        final body = {'title': title.text.trim(), 'description': desc.text.trim(), 'status': status};
        if (idea == null) {
          await Api.post('/personal/ideas', body);
        } else {
          await Api.patch('/personal/ideas/${idea['id']}', body);
        }
      }
      _reload();
    } catch (e) {
      if (mounted) toast(context, '$e');
    }
  }

  Widget _chip(String label, Color color) {
    final sel = _status == label;
    return GestureDetector(
      onTap: () {
        setState(() => _status = label);
        WidgetsBinding.instance.addPostFrameCallback((_) => _key.currentState?.reload());
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        margin: const EdgeInsets.only(right: 8),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
        decoration: BoxDecoration(
          color: sel ? color : color.withAlpha(context.isDark ? 70 : 110),
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: sel ? context.ink : Colors.transparent, width: 1.5),
        ),
        child: Text(label[0].toUpperCase() + label.substring(1),
            style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: context.isDark && !sel ? context.ink : C.dark)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Column(children: [
        SizedBox(
          height: 44,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            children: [_chip('all', C.blue), for (final s in _ideaStatuses) _chip(s, _statusColor(s))],
          ),
        ),
        const SizedBox(height: 6),
        Expanded(
          child: AsyncList(
            key: _key,
            load: () async {
              final all = items(await Api.get('/personal/ideas'));
              return _status == 'all' ? all : all.where((e) => '${e['status']}' == _status).toList();
            },
            empty: 'No ideas here yet. Only you can see them.',
            row: (c, i, reload) {
              final st = '${i['status'] ?? 'idea'}';
              final desc = '${i['description'] ?? ''}'.trim();
              return GestureDetector(
                onTap: () => _edit(i),
                child: Pastel(
                  color: _statusColor(st),
                  radius: 30,
                  padding: const EdgeInsets.all(18),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Tag(st),
                    const SizedBox(height: 12),
                    Text('${i['title']}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                    if (desc.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(desc, maxLines: 3, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)),
                    ],
                  ]),
                ),
              );
            },
          ),
        ),
      ]),
      floatingActionButton: FloatingActionButton(heroTag: 'p-idea', onPressed: () => _edit(), child: const Icon(Icons.add)),
    );
  }
}

// ---------------------------------------------------------------- tasks

class _PersonalTasks extends StatefulWidget {
  final VoidCallback onChanged;
  const _PersonalTasks({required this.onChanged});
  @override
  State<_PersonalTasks> createState() => _PersonalTasksState();
}

class _PersonalTasksState extends State<_PersonalTasks> {
  final _key = GlobalKey<AsyncListState>();
  String _filter = 'open';

  void _reload() {
    _key.currentState?.reload();
    widget.onChanged();
  }

  String _ymd(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  Future<void> _add() async {
    final title = TextEditingController();
    DateTime? due;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          title: const Text('New task'),
          content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            TextField(controller: title, autofocus: true, decoration: const InputDecoration(labelText: 'Title')),
            const SizedBox(height: 12),
            Row(children: [
              OutlinedButton.icon(
                icon: const Icon(Icons.event_outlined, size: 18),
                label: Text(due == null ? 'Due date' : _ymd(due!)),
                onPressed: () async {
                  final d = await showDatePicker(
                      context: c,
                      initialDate: due ?? DateTime.now(),
                      firstDate: DateTime.now().subtract(const Duration(days: 365)),
                      lastDate: DateTime.now().add(const Duration(days: 365 * 5)));
                  if (d != null) set(() => due = d);
                },
              ),
              if (due != null) IconButton(onPressed: () => set(() => due = null), icon: const Icon(Icons.close)),
            ]),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Save')),
          ],
        ),
      ),
    );
    if (ok != true || title.text.trim().isEmpty) return;
    try {
      await Api.post('/personal/todos', {'title': title.text.trim(), if (due != null) 'due_date': _ymd(due!)});
      _reload();
    } catch (e) {
      if (mounted) toast(context, '$e');
    }
  }

  bool _overdue(Map<String, dynamic> t) {
    if (t['done'] == true || t['due_date'] == null) return false;
    return shortDate(t['due_date']).compareTo(_ymd(DateTime.now())) <= 0;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.all(8),
          child: SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'open', label: Text('Open')),
              ButtonSegment(value: 'done', label: Text('Done')),
              ButtonSegment(value: 'all', label: Text('All')),
            ],
            selected: {_filter},
            onSelectionChanged: (s) {
              setState(() => _filter = s.first);
              WidgetsBinding.instance.addPostFrameCallback((_) => _key.currentState?.reload());
            },
          ),
        ),
        Expanded(
          child: AsyncList(
            key: _key,
            load: () async {
              final all = items(await Api.get('/personal/todos'));
              if (_filter == 'open') return all.where((t) => t['done'] != true).toList();
              if (_filter == 'done') return all.where((t) => t['done'] == true).toList();
              return all;
            },
            empty: 'No tasks here. Only you can see them.',
            row: (c, t, reload) => GCard(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
              child: ListTile(
                tileColor: Colors.transparent,
                leading: Checkbox(
                  value: t['done'] == true,
                  onChanged: (v) async {
                    try {
                      await Api.patch('/personal/todos/${t['id']}', {'done': v == true});
                    } catch (e) {
                      if (c.mounted) toast(c, '$e');
                    }
                    _reload();
                  },
                ),
                title: Text('${t['title']}',
                    style: t['done'] == true ? const TextStyle(decoration: TextDecoration.lineThrough) : null),
                subtitle: t['due_date'] == null
                    ? null
                    : Text('due ${shortDate(t['due_date'])}', style: TextStyle(color: _overdue(t) ? C.coral : null)),
                trailing: IconButton(
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () async {
                    if (!await confirmDelete(c, '“${t['title']}”')) return;
                    try {
                      await Api.del('/personal/todos/${t['id']}');
                    } catch (e) {
                      if (c.mounted) toast(c, '$e');
                    }
                    _reload();
                  },
                ),
              ),
            ),
          ),
        ),
      ]),
      floatingActionButton: FloatingActionButton(heroTag: 'p-task', onPressed: _add, child: const Icon(Icons.add)),
    );
  }
}

// ---------------------------------------------------------------- map

class _PersonalMap extends StatefulWidget {
  final VoidCallback onChanged;
  const _PersonalMap({required this.onChanged});
  @override
  State<_PersonalMap> createState() => _PersonalMapState();
}

class _PersonalMapState extends State<_PersonalMap> {
  bool _loading = true;
  String _err = '';
  List<Map<String, dynamic>> _pins = [];
  List<String> _tags = ['visited', 'next meet point', 'good place'];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _err = '';
    });
    try {
      _pins = items(await Api.get('/personal/pins')).where((e) => e['latitude'] != null && e['longitude'] != null).toList();
      final t = await Api.get('/personal/pins/tags');
      if (t is Map && t['items'] is List) _tags = (t['items'] as List).map((e) => '$e').toList();
    } catch (e) {
      _err = '$e';
    }
    if (mounted) setState(() => _loading = false);
  }

  LatLng? _pt(Map<String, dynamic> e) {
    final la = double.tryParse('${e['latitude']}');
    final lo = double.tryParse('${e['longitude']}');
    return (la == null || lo == null) ? null : LatLng(la, lo);
  }

  Future<void> _addPin(LatLng p) async {
    final title = TextEditingController();
    final note = TextEditingController();
    final tag = TextEditingController(text: _tags.isNotEmpty ? _tags.first : 'saved');
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (c) => Padding(
        padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MediaQuery.of(c).viewInsets.bottom),
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Pin this place', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
            const SizedBox(height: 10),
            TextField(controller: title, autofocus: true, decoration: const InputDecoration(labelText: 'Title')),
            const SizedBox(height: 8),
            TextField(controller: note, decoration: const InputDecoration(labelText: 'Note')),
            const SizedBox(height: 8),
            TextField(controller: tag, decoration: const InputDecoration(labelText: 'Tag')),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 4, children: [
              for (final t in _tags) ActionChip(label: Text(t), onPressed: () => tag.text = t),
            ]),
            const SizedBox(height: 12),
            Row(mainAxisAlignment: MainAxisAlignment.end, children: [
              TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
              const SizedBox(width: 8),
              FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Save')),
            ]),
          ]),
        ),
      ),
    );
    if (ok != true || title.text.trim().isEmpty) return;
    try {
      await Api.post('/personal/pins', {
        'title': title.text.trim(),
        'note': note.text.trim(),
        'tag': tag.text.trim().isEmpty ? 'saved' : tag.text.trim(),
        'address': '',
        'latitude': p.latitude,
        'longitude': p.longitude,
      });
      await _load();
      widget.onChanged();
    } catch (e) {
      if (mounted) toast(context, '$e');
    }
  }

  void _show(Map<String, dynamic> e) {
    showModalBottomSheet(
      context: context,
      builder: (c) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${e['title']}', style: Theme.of(c).textTheme.titleLarge),
            const SizedBox(height: 6),
            Tag('${e['tag'] ?? 'saved'}', color: C.green),
            if ('${e['note'] ?? ''}'.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Text('${e['note']}')),
            if ('${e['address'] ?? ''}'.isNotEmpty) Text('${e['address']}'),
            TextButton.icon(
                onPressed: () async {
                  Navigator.pop(c);
                  if (!mounted || !await confirmDelete(context, 'this pin')) return;
                  try {
                    await Api.del('/personal/pins/${e['id']}');
                  } catch (er) {
                    if (mounted) toast(context, '$er');
                  }
                  await _load();
                  widget.onChanged();
                },
                icon: const Icon(Icons.delete_outline),
                label: const Text('Delete pin')),
          ]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final markers = <Marker>[];
    for (final e in _pins) {
      final p = _pt(e);
      if (p == null) continue;
      markers.add(Marker(
        point: p,
        width: 40,
        height: 40,
        child: GestureDetector(onTap: () => _show(e), child: const Icon(Icons.location_on, size: 40, color: Colors.red)),
      ));
    }
    return Column(children: [
      if (_err.isNotEmpty) Padding(padding: const EdgeInsets.all(8), child: Text(_err)),
      Expanded(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(28),
            child: Stack(children: [
              FlutterMap(
                options: MapOptions(
                  initialCenter: markers.isNotEmpty ? markers.first.point : const LatLng(23.0225, 72.5714),
                  initialZoom: 11,
                  onLongPress: (tp, p) => _addPin(p),
                ),
                children: [
                  TileLayer(urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png', userAgentPackageName: 'pro.yashchauhan.glob_app'),
                  MarkerLayer(markers: markers),
                ],
              ),
              if (_loading) const Positioned(top: 8, right: 8, child: CircularProgressIndicator()),
              const Positioned(
                  bottom: 8,
                  left: 8,
                  child: Card(child: Padding(padding: EdgeInsets.all(8), child: Text('Long-press the map to pin a place. Only you see these.')))),
            ]),
          ),
        ),
      ),
    ]);
  }
}
