// Copyright (c) 2026 Contributors to the Suwayomi project
//
// LOCAL MOD: local files source — pick and read CBZ/ZIP comics from device storage.

import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';

import '../../../utils/extensions/custom_extensions.dart';
import '../../../utils/misc/toast/toast.dart';
import '../../../widgets/desktop/desktop_top_bar.dart';
import '../../../widgets/shell/detail_navigation_shell_screen.dart';
import '../data/local_comic_store.dart';

String _formatSize(int bytes) {
  if (bytes >= 1 << 30) return '${(bytes / (1 << 30)).toStringAsFixed(1)} GB';
  if (bytes >= 1 << 20) return '${(bytes / (1 << 20)).toStringAsFixed(1)} MB';
  if (bytes >= 1 << 10) return '${(bytes / (1 << 10)).toStringAsFixed(1)} KB';
  return '$bytes B';
}

class LocalFilesScreen extends ConsumerStatefulWidget {
  const LocalFilesScreen({super.key});

  @override
  ConsumerState<LocalFilesScreen> createState() => _LocalFilesScreenState();
}

class _LocalFilesScreenState extends ConsumerState<LocalFilesScreen> {
  List<LocalComic>? _comics;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    final comics = await listLocalComics();
    if (mounted) setState(() => _comics = comics);
  }

  Future<void> _add() async {
    final toast = ref.read(toastProvider);
    final added = await importLocalComics();
    await _reload();
    if (!mounted) return;
    if (added > 0) {
      toast?.show('${context.l10n.modLocalFilesAdded} ($added)');
    }
  }

  Future<void> _delete(LocalComic comic) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(context.l10n.modLocalFilesDeleteTitle),
        content: Text(context.l10n.modLocalFilesDeleteBody(comic.name)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(MaterialLocalizations.of(ctx).cancelButtonLabel),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: ctx.theme.colorScheme.error,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(context.l10n.delete),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await deleteLocalComic(comic);
    await _reload();
  }

  Future<void> _open(LocalComic comic) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => comic.isPdf
            ? LocalPdfReaderScreen(comic: comic)
            : LocalComicReaderScreen(comic: comic),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final topBar = showsMergedTopBar(context);
    final title = Text(context.l10n.modLocalFiles);
    final comics = _comics;
    final body = Scaffold(
      appBar: topBar
          ? null
          : AppBar(
              leading: detailNavigationBackButton(context),
              title: title,
              actions: [
                IconButton(
                  tooltip: context.l10n.modLocalFilesAdd,
                  icon: const Icon(Icons.add),
                  onPressed: _add,
                ),
              ],
            ),
      body: RefreshIndicator(
        onRefresh: _reload,
        child: comics == null
            ? const Center(child: CircularProgressIndicator())
            : comics.isEmpty
            ? ListView(
                padding: const EdgeInsets.all(24),
                children: [
                  const SizedBox(height: 80),
                  const Icon(Icons.folder_open, size: 56),
                  const SizedBox(height: 12),
                  Text(
                    context.l10n.modLocalFilesEmpty,
                    textAlign: TextAlign.center,
                    style: context.textTheme.bodyLarge,
                  ),
                  const SizedBox(height: 16),
                  Center(
                    child: FilledButton.icon(
                      onPressed: _add,
                      icon: const Icon(Icons.add),
                      label: Text(context.l10n.modLocalFilesAdd),
                    ),
                  ),
                ],
              )
            : ListView.builder(
                padding: const EdgeInsets.symmetric(vertical: 8),
                itemCount: comics.length + (topBar ? 1 : 0),
                itemBuilder: (context, index) {
                  if (topBar && index == 0) {
                    return Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              context.l10n.modLocalFilesSubtitle,
                              style: context.textTheme.bodyMedium,
                            ),
                          ),
                          IconButton(
                            tooltip: context.l10n.modLocalFilesAdd,
                            icon: const Icon(Icons.add),
                            onPressed: _add,
                          ),
                        ],
                      ),
                    );
                  }
                  final comic = comics[topBar ? index - 1 : index];
                  return ListTile(
                    leading: Icon(
                      comic.isPdf
                          ? Icons.picture_as_pdf_outlined
                          : Icons.menu_book_outlined,
                    ),
                    title: Text(
                      comic.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(
                      '${_formatSize(comic.size)} · ${comic.extension.toUpperCase()}',
                    ),
                    onTap: () => _open(comic),
                    trailing: PopupMenuButton<String>(
                      onSelected: (v) {
                        if (v == 'delete') _delete(comic);
                      },
                      itemBuilder: (ctx) => [
                        PopupMenuItem(
                          value: 'delete',
                          child: Text(ctx.l10n.delete),
                        ),
                      ],
                    ),
                  );
                },
              ),
      ),
    );
    return titleTopBarSlot(
      topBar: topBar,
      leading: detailNavigationBackButton(context),
      title: title,
      child: body,
    );
  }
}

class LocalPdfReaderScreen extends StatelessWidget {
  const LocalPdfReaderScreen({super.key, required this.comic});

  final LocalComic comic;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(comic.name, overflow: TextOverflow.ellipsis)),
      body: PdfViewer.file(comic.file.path),
    );
  }
}

class LocalComicReaderScreen extends StatefulWidget {
  const LocalComicReaderScreen({super.key, required this.comic});

  final LocalComic comic;

  @override
  State<LocalComicReaderScreen> createState() => _LocalComicReaderScreenState();
}

class _LocalComicReaderScreenState extends State<LocalComicReaderScreen> {
  LocalComicArchive? _archive;
  Object? _error;
  final _controller = PageController();
  int _index = 0;

  @override
  void initState() {
    super.initState();
    _openArchive();
  }

  Future<void> _openArchive() async {
    try {
      final archive = await openLocalComicArchive(widget.comic);
      if (!mounted) {
        archive.close();
        return;
      }
      setState(() => _archive = archive);
    } catch (error) {
      if (mounted) setState(() => _error = error);
    }
  }

  @override
  void dispose() {
    _archive?.close();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final archive = _archive;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.comic.name, overflow: TextOverflow.ellipsis),
      ),
      backgroundColor: Colors.black,
      body: _error != null
          ? Center(
              child: Text(
                context.l10n.modLocalComicLoadFailed,
                style: const TextStyle(color: Colors.white),
              ),
            )
          : archive == null
          ? const Center(child: CircularProgressIndicator())
          : archive.pageCount == 0
          ? Center(
              child: Text(
                context.l10n.modLocalComicNoPages,
                style: const TextStyle(color: Colors.white),
              ),
            )
          : Stack(
              children: [
                PageView.builder(
                  controller: _controller,
                  itemCount: archive.pageCount,
                  onPageChanged: (i) => setState(() => _index = i),
                  itemBuilder: (context, i) => InteractiveViewer(
                    minScale: 1,
                    maxScale: 5,
                    child: Center(
                      child: Image.memory(
                        archive.readPage(i),
                        fit: BoxFit.contain,
                        gaplessPlayback: true,
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: 12,
                  bottom: 12,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: Colors.black54,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      child: Text(
                        '${_index + 1} / ${archive.pageCount}',
                        style: const TextStyle(color: Colors.white),
                      ),
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}
