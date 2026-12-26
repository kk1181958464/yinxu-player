import 'dart:async';
import 'dart:convert';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/song.dart';
import '../providers/app_provider.dart';
import '../theme/app_theme.dart';
import '../widgets/song_tile.dart';
import '../widgets/ui_primitives.dart';

class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  static const _recentKey = 'kugou_recent_searches';
  static const _pageSize = 30;

  final _ctrl = TextEditingController();
  final _focus = FocusNode();
  Timer? _debounce;
  List<String> _recent = const [];
  List<SongItem> _songs = const [];
  String _searched = '';
  int _page = 1;
  int _total = 0;
  bool _loading = false;
  bool _pageLoading = false;
  String _error = '';
  String _pageError = '';
  int _reqId = 0;

  int get _pageCount => _total > 0 ? (_total / _pageSize).ceil().clamp(1, 9999) : 1;

  @override
  void initState() {
    super.initState();
    _loadRecent();
    _focus.addListener(() {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _ctrl.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _loadRecent() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_recentKey);
      if (raw == null || raw.isEmpty) return;
      final list = jsonDecode(raw);
      if (list is List && mounted) {
        setState(() => _recent = list.map((e) => e.toString()).take(6).toList());
      }
    } catch (_) {}
  }

  Future<void> _saveRecent(String kw) async {
    final trimmed = kw.trim();
    if (trimmed.isEmpty) return;
    final next = [trimmed, ..._recent.where((e) => e != trimmed)].take(6).toList();
    setState(() => _recent = next);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_recentKey, jsonEncode(next));
    } catch (_) {}
  }

  Future<void> _clearRecent() async {
    setState(() => _recent = const []);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_recentKey);
    } catch (_) {}
  }

  void _onChanged(String value) {
    _debounce?.cancel();
    final q = value.trim();
    if (q.isEmpty) {
      setState(() {
        _songs = const [];
        _searched = '';
        _error = '';
        _pageError = '';
        _loading = false;
        _pageLoading = false;
        _page = 1;
        _total = 0;
      });
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 420), () {
      if (q != _searched) _runSearch(q);
    });
  }

  Future<void> _runSearch(String raw) async {
    final q = raw.trim();
    if (q.isEmpty) return;
    final id = ++_reqId;
    setState(() {
      _loading = true;
      _pageLoading = false;
      _page = 1;
      _total = 0;
      _error = '';
      _pageError = '';
    });
    final api = context.read<AppProvider>().api;
    try {
      final res = await api.searchSongsPage(q, page: 1, pagesize: _pageSize);
      if (!mounted || id != _reqId) return;
      setState(() {
        _songs = res.songs;
        _searched = q;
        _page = res.page;
        _total = res.total;
        _loading = false;
      });
      if (res.songs.isNotEmpty) _saveRecent(q);
    } catch (e) {
      if (!mounted || id != _reqId) return;
      setState(() {
        _songs = const [];
        _searched = q;
        _page = 1;
        _total = 0;
        _error = e.toString().replaceFirst('Exception: ', '');
        _loading = false;
      });
    }
  }

  Future<void> _goToPage(int target) async {
    if (_searched.isEmpty || _loading || _pageLoading) return;
    final nextPage = target.clamp(1, _pageCount);
    if (nextPage == _page) return;
    final id = ++_reqId;
    setState(() {
      _pageLoading = true;
      _pageError = '';
    });
    final api = context.read<AppProvider>().api;
    try {
      final res = await api.searchSongsPage(_searched, page: nextPage, pagesize: _pageSize);
      if (!mounted || id != _reqId) return;
      setState(() {
        _songs = res.songs;
        _page = res.page;
        _total = res.total;
        _pageLoading = false;
      });
    } catch (e) {
      if (!mounted || id != _reqId) return;
      setState(() {
        _pageError = e.toString().replaceFirst('Exception: ', '');
        _pageLoading = false;
      });
    }
  }

  void _pickRecent(String kw) {
    _ctrl.text = kw;
    _ctrl.selection = TextSelection.collapsed(offset: kw.length);
    FocusScope.of(context).unfocus();
    _runSearch(kw);
  }

  @override
  Widget build(BuildContext context) {
    final topInset = MediaQuery.viewPaddingOf(context).top;
    final bottomPad = MediaQuery.paddingOf(context).bottom + 18;
    return ListView(
      padding: EdgeInsets.fromLTRB(16, topInset + 14, 16, bottomPad),
      children: [
        const Text(
          '搜索',
          style: TextStyle(
            color: AppColors.text,
            fontSize: 27,
            fontWeight: FontWeight.w700,
            height: 1.1,
            letterSpacing: -0.68,
          ),
        ),
        const SizedBox(height: 5),
        const Text(
          '搜索歌曲与艺人，结果会即时出现。',
          style: TextStyle(
            color: AppColors.text2,
            fontSize: 12.5,
            height: 1.55,
          ),
        ),
        const SizedBox(height: 18),

        // .search-field
        Container(
          height: 44,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: _focus.hasFocus
                ? Colors.white.withValues(alpha: 0.09)
                : Colors.white.withValues(alpha: 0.07),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: _focus.hasFocus
                  ? AppColors.accent.withValues(alpha: 0.5)
                  : Colors.transparent,
            ),
          ),
          child: Row(
            children: [
              const Icon(Icons.search_rounded, size: 17, color: AppColors.text3),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  controller: _ctrl,
                  focusNode: _focus,
                  textInputAction: TextInputAction.search,
                  style: const TextStyle(color: AppColors.text, fontSize: 14),
                  decoration: const InputDecoration(
                    hintText: '搜索歌曲、艺人',
                    hintStyle: TextStyle(color: AppColors.text3, fontSize: 14),
                    border: InputBorder.none,
                    isDense: true,
                    contentPadding: EdgeInsets.zero,
                  ),
                  onChanged: (v) {
                    setState(() {});
                    _onChanged(v);
                  },
                  onSubmitted: (v) {
                    _debounce?.cancel();
                    _runSearch(v);
                  },
                ),
              ),
              if (_ctrl.text.isNotEmpty)
                GestureDetector(
                  onTap: () {
                    _ctrl.clear();
                    _onChanged('');
                  },
                  child: Container(
                    width: 24,
                    height: 24,
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.1),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(Icons.close_rounded, size: 14, color: AppColors.text2),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 18),

        if (_loading)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 64),
            child: Center(
              child: CircularProgressIndicator(color: AppColors.accent, strokeWidth: 2.3),
            ),
          )
        else if (_error.isNotEmpty)
          StatePanel(
            icon: Icons.error_outline_rounded,
            title: '搜索失败',
            description: _error,
            action: AppButton(
              label: '重试',
              icon: const Icon(Icons.refresh_rounded, size: 15),
              variant: AppBtnVariant.secondary,
              onPressed: () => _runSearch(_ctrl.text),
            ),
          )
        else if (_searched.isNotEmpty) ...[
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              const Text(
                '搜索结果',
                style: TextStyle(
                  color: AppColors.text,
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const Spacer(),
              Text(
                _total > 0
                    ? '共 $_total 首'
                    : (_songs.isNotEmpty ? '${_songs.length} 首' : '无结果'),
                style: const TextStyle(color: AppColors.text3, fontSize: 11),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (_songs.isEmpty)
            StatePanel(
              icon: Icons.search_rounded,
              title: '没有找到「$_searched」',
              description: '换一个关键词，或检查是否有错别字。',
            )
          else ...[
            const SongListHeader(hasAction: true),
            const SizedBox(height: 2),
            ...List.generate(
              _songs.length,
              (i) => SongTile(
                song: _songs[i],
                contextQueue: _songs,
                indexNumber: i + 1,
                showAddToPlaylist: true,
              ),
            ),
            if (_total > _pageSize) ...[
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  AppButton(
                    label: '上一页',
                    variant: AppBtnVariant.secondary,
                    height: 30,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    fontSize: 12,
                    onPressed: (_page > 1 && !_pageLoading) ? () => _goToPage(_page - 1) : null,
                  ),
                  const SizedBox(width: 10),
                  SizedBox(
                    width: 84,
                    child: Text(
                      _pageLoading ? '加载中…' : '第 $_page / $_pageCount 页',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: AppColors.text3,
                        fontSize: 11.5,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  AppButton(
                    label: '下一页',
                    variant: AppBtnVariant.secondary,
                    height: 30,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    fontSize: 12,
                    onPressed:
                        (_page < _pageCount && !_pageLoading) ? () => _goToPage(_page + 1) : null,
                  ),
                ],
              ),
            ],
            if (_pageError.isNotEmpty) ...[
              const SizedBox(height: 12),
              FormErrorBanner(message: _pageError),
            ],
          ],
        ] else if (_recent.isNotEmpty) ...[
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              const Text(
                '最近搜索',
                style: TextStyle(
                  color: AppColors.text,
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const Spacer(),
              GestureDetector(
                onTap: _clearRecent,
                child: const Padding(
                  padding: EdgeInsets.symmetric(vertical: 4, horizontal: 2),
                  child: Text(
                    '清空',
                    style: TextStyle(
                      color: AppColors.accent,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: _recent
                .map(
                  (kw) => GestureDetector(
                    onTap: () => _pickRecent(kw),
                    child: Container(
                      height: 30,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.07),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            kw,
                            style: const TextStyle(color: AppColors.text2, fontSize: 12),
                          ),
                        ],
                      ),
                    ),
                  ),
                )
                .toList(),
          ),
        ] else
          const StatePanel(
            icon: Icons.search_rounded,
            title: '搜索曲库',
            description: '输入歌名或艺人，搜索结果会即时出现。',
          ),
      ],
    );
  }
}
