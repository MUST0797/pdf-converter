import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';
import 'dart:ui' show Size;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;
import 'package:open_filex/open_filex.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart' show Printing;
import 'package:share_plus/share_plus.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;

import 'main.dart';

String _mb(int bytes) => bytes >= 1048576
    ? '${(bytes / 1048576).toStringAsFixed(2)} MB'
    : '${(bytes / 1024).toStringAsFixed(0)} KB';

class InfoResultScreen extends StatelessWidget {
  final File file;
  final String info;
  const InfoResultScreen({super.key, required this.file, required this.info});

  @override
  Widget build(BuildContext context) {
          if (true) return ResultScreen(file: file, info: info);
    return Scaffold(
      appBar: AppBar(title: const Text('Done')),
      body: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.check_circle, size: 80, color: Colors.green),
            const SizedBox(height: 16),
            Text(file.path.split('/').last, textAlign: TextAlign.center),
            const SizedBox(height: 12),
            Text(info,
                textAlign: TextAlign.center,
                style: const TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 32),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: () => OpenFilex.open(file.path),
                icon: const Icon(Icons.open_in_new),
                label: const Text('Open'),
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: () => Share.shareXFiles([XFile(file.path)]),
                icon: const Icon(Icons.share),
                label: const Text('Share'),
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: TextButton.icon(
                onPressed: () => Navigator.pushReplacement(
                  context,
                  MaterialPageRoute(builder: (_) => const MyFilesScreen()),
                ),
                icon: const Icon(Icons.folder),
                label: const Text('My Files'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

String _baseOf(String name) =>
    name.replaceAll(RegExp(r'\.pdf$', caseSensitive: false), '');

// =====================================================================
//  PDF COMPRESSOR  (High / Normal / Low)
// =====================================================================

class _Level {
  final String name;
  final String hint;
  final double dpi;
  final double ratio;
  final int qMin;
  final int qMax;
  const _Level(
      this.name, this.hint, this.dpi, this.ratio, this.qMin, this.qMax);
}

const _levels = [
  _Level('High', 'Clear quality, size ~50%', 200, 0.5, 60, 92),
  _Level('Normal', 'Good quality, size ~25%', 160, 0.25, 40, 85),
  _Level('Low', 'Konjam soft, size ~12%', 120, 0.125, 20, 70),
];

class _Samp {
  final Uint8List px;
  final int w;
  final int h;
  _Samp(this.px, this.w, this.h);
}

class _CompressResult {
  final Uint8List bytes;
  final String note;
  _CompressResult(this.bytes, this.note);
}

Uint8List _encodeJpg(Uint8List px, int w, int h, int q) {
  final rgb = Uint8List(w * h * 3);
  var o = 0;
  for (var i = 0; i < w * h; i++) {
    final a = px[i * 4 + 3];
    rgb[o++] = 255 - a * (255 - px[i * 4]) ~/ 255;
    rgb[o++] = 255 - a * (255 - px[i * 4 + 1]) ~/ 255;
    rgb[o++] = 255 - a * (255 - px[i * 4 + 2]) ~/ 255;
  }
  final image = img.Image.fromBytes(
      width: w, height: h, bytes: rgb.buffer, numChannels: 3);
  return img.encodeJpg(image, quality: q);
}

// JPEG encoding runs in a background isolate so the app does not freeze
Future<Uint8List> _jpgIsolate(Uint8List px, int w, int h, int q) =>
    Isolate.run(() => _encodeJpg(px, w, h, q));

Future<_CompressResult> _compress(Uint8List bytes, _Level lv,
    void Function(double p, String s) progress) async {
  final target = (bytes.length * lv.ratio).round();
  progress(0.02, 'Checking PDF...');

  final sfDoc = sf.PdfDocument(inputBytes: bytes);
  final n = sfDoc.pages.count;
  final sizes = <Size>[for (var i = 0; i < n; i++) sfDoc.pages[i].size];

  // Step 1: lossless structure compression (keeps text selectable)
  sfDoc.compressionLevel = sf.PdfCompressionLevel.best;
  sfDoc.fileStructure.incrementalUpdate = false;
  final light = Uint8List.fromList(await sfDoc.save());
  sfDoc.dispose();
  if (light.length <= target) {
    return _CompressResult(light, 'Text kept (select / copy panna mudiyum)');
  }

  // Step 2: find the best JPEG quality for the target size using sample pages
  final idx = <int>{0, n ~/ 2, n - 1}.toList();
  final samples = <_Samp>[];
  for (final i in idx) {
    final r = await Printing.raster(bytes, pages: [i], dpi: lv.dpi).first;
    samples.add(_Samp(r.pixels, r.width, r.height));
  }
  var lo = lv.qMin;
  var hi = lv.qMax;
  var best = lv.qMin;
  while (lo <= hi) {
    final mid = (lo + hi) ~/ 2;
    progress(0.05, 'Tuning quality ($mid)...');
    var total = 0;
    for (final s in samples) {
      total += (await _jpgIsolate(s.px, s.w, s.h, mid)).length;
    }
    final est = total / samples.length * n;
    if (est <= target) {
      best = mid;
      lo = mid + 1;
    } else {
      hi = mid - 1;
    }
  }

  // Step 3: rebuild the PDF page by page
  final doc = pw.Document();
  for (var i = 0; i < n; i++) {
    progress(0.1 + 0.85 * i / n, 'Page ${i + 1} / $n');
    final r = await Printing.raster(bytes, pages: [i], dpi: lv.dpi).first;
    final jpg = await _jpgIsolate(r.pixels, r.width, r.height, best);
    final image = pw.MemoryImage(jpg);
    final w = sizes[i].width;
    final h = sizes[i].height;
    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat(w, h),
        margin: pw.EdgeInsets.zero,
        build: (_) => pw.Image(image, width: w, height: h, fit: pw.BoxFit.fill),
      ),
    );
  }
  final out = await doc.save();
  if (out.length >= bytes.length * 0.98) {
    return _CompressResult(bytes, 'Already optimized. Size kuraikka mudiyala');
  }
  return _CompressResult(
      out, 'Pages image-aa maaritchu (text select panna mudiyaadhu)');
}

class PdfCompressScreen extends StatefulWidget {
  const PdfCompressScreen({super.key});

  @override
  State<PdfCompressScreen> createState() => _PdfCompressScreenState();
}

class _PdfCompressScreenState extends State<PdfCompressScreen> {
  String? _path;
  String? _name;
  int _size = 0;
  int _level = 1;
  bool _busy = false;
  double _p = 0;
  String _status = '';

  Future<void> _pick() async {
    final res = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['pdf'],
    );
    if (res == null || res.files.single.path == null) return;
    final path = res.files.single.path!;
    final size = await File(path).length();
    setState(() {
      _path = path;
      _name = res.files.single.name;
      _size = size;
    });
  }

  Future<void> _run() async {
    setState(() {
      _busy = true;
      _p = 0;
      _status = 'Starting...';
    });
    try {
      final bytes = await File(_path!).readAsBytes();
      final res = await _compress(bytes, _levels[_level], (p, s) {
        if (mounted) {
          setState(() {
            _p = p;
            _status = s;
          });
        }
      });
      final dir = await pdfDir();
      final file = File(
          '${dir.path}/${_baseOf(_name!)}_compressed_${DateTime.now().millisecondsSinceEpoch}.pdf');
      await file.writeAsBytes(res.bytes, flush: true);
      final saved = 100 - (res.bytes.length * 100 ~/ bytes.length);
      if (!mounted) return;
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(
          builder: (_) => InfoResultScreen(
            file: file,
            info: '${_mb(bytes.length)}  →  ${_mb(res.bytes.length)}  ($saved% kuraivu)\n${res.note}',
          ),
        ),
      );
    } catch (e) {
      if (mounted) snack(context, 'Compress aagala: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Compress PDF')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _busy ? null : _pick,
        icon: const Icon(Icons.folder_open),
        label: const Text('Select PDF'),
      ),
      body: Column(
        children: [
          Expanded(
            child: _name == null
                ? const Center(child: Text('PDF file select pannunga'))
                : ListView(
                    padding: const EdgeInsets.all(20),
                    children: [
                      const Icon(Icons.picture_as_pdf,
                          size: 56, color: Colors.red),
                      const SizedBox(height: 8),
                      Text(_name!,
                          textAlign: TextAlign.center,
                          style: const TextStyle(fontWeight: FontWeight.w600)),
                      Text('Size: ${_mb(_size)}',
                          textAlign: TextAlign.center),
                      const SizedBox(height: 20),
                      for (var i = 0; i < _levels.length; i++)
                        Card(
                          color: _level == i
                              ? Theme.of(context).colorScheme.primaryContainer
                              : null,
                          child: ListTile(
                            onTap: _busy ? null : () => setState(() => _level = i),
                            leading: Icon(_level == i
                                ? Icons.radio_button_checked
                                : Icons.radio_button_off),
                            title: Text(_levels[i].name),
                            subtitle: Text(
                                '${_levels[i].hint}\n${_mb(_size)}  →  ~${_mb((_size * _levels[i].ratio).round())}'),
                            isThreeLine: true,
                          ),
                        ),
                      const SizedBox(height: 8),
                      const Text(
                        'Note: Size kuraikka pages image-aa maarum (text select / copy panna mudiyaadhu). Final size PDF content-ah poruthu konjam maarum.',
                        style: TextStyle(fontSize: 12),
                      ),
                      if (_busy) ...[
                        const SizedBox(height: 16),
                        LinearProgressIndicator(value: _p > 0 ? _p : null),
                        const SizedBox(height: 6),
                        Text(_status, textAlign: TextAlign.center),
                      ],
                    ],
                  ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 80),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: (_path == null || _busy) ? null : _run,
                  icon: const Icon(Icons.compress),
                  label: Text(_busy ? 'Compressing...' : 'Compress'),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// =====================================================================
//  MERGE PDFs
// =====================================================================

class _MergeItem {
  final String path;
  final String name;
  final int size;
  _MergeItem(this.path, this.name, this.size);
}

class PdfMergeScreen extends StatefulWidget {
  const PdfMergeScreen({super.key});

  @override
  State<PdfMergeScreen> createState() => _PdfMergeScreenState();
}

class _PdfMergeScreenState extends State<PdfMergeScreen> {
  final List<_MergeItem> _items = [];
  bool _busy = false;

  Future<void> _add() async {
    final res = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['pdf'],
      allowMultiple: true,
    );
    if (res == null) return;
    for (final f in res.files) {
      if (f.path == null) continue;
      final size = await File(f.path!).length();
      _items.add(_MergeItem(f.path!, f.name, size));
    }
    if (mounted) setState(() {});
  }

  Future<void> _merge() async {
    setState(() => _busy = true);
    try {
      final doc = sf.PdfDocument();
      final all = <List<int>>[];
      for (final it in _items) {
        all.add(await File(it.path).readAsBytes());
      }
            await _mergeInto(doc, all);
      final out = Uint8List.fromList(await doc.save());
      doc.dispose();
      final dir = await pdfDir();
      final file = File(
          '${dir.path}/merged_${DateTime.now().millisecondsSinceEpoch}.pdf');
      await file.writeAsBytes(out, flush: true);
      if (!mounted) return;
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(
          builder: (_) => InfoResultScreen(
            file: file,
            info: '${_items.length} PDFs merged  (${_mb(out.length)})',
          ),
        ),
      );
    } catch (e) {
      if (mounted) snack(context, 'Merge aagala: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Merge PDF')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _busy ? null : _add,
        icon: const Icon(Icons.add),
        label: const Text('Add PDFs'),
      ),
      body: Column(
        children: [
          Expanded(
            child: _items.isEmpty
                ? const Center(
                    child: Text('2 or more PDFs add pannunga\n(drag panni order maathalaam)',
                        textAlign: TextAlign.center))
                : ReorderableListView.builder(
                    itemCount: _items.length,
                    onReorder: (o, n) {
                      setState(() {
                        if (n > o) n--;
                        _items.insert(n, _items.removeAt(o));
                      });
                    },
                    itemBuilder: (_, i) {
                      final it = _items[i];
                      return ListTile(
                        key: ValueKey('${it.path}_$i'),
                        leading: CircleAvatar(child: Text('${i + 1}')),
                        title: Text(it.name,
                            maxLines: 1, overflow: TextOverflow.ellipsis),
                        subtitle: Text(_mb(it.size)),
                        trailing: IconButton(
                          icon: const Icon(Icons.close),
                          onPressed: () => setState(() => _items.removeAt(i)),
                        ),
                      );
                    },
                  ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 80),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: (_items.length < 2 || _busy) ? null : _merge,
                  icon: _busy
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.merge_type),
                  label: Text(_busy ? 'Merging...' : 'Merge ${_items.length} PDFs'),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// =====================================================================
//  REMOVE PAGES
// =====================================================================

class PdfRemovePagesScreen extends StatefulWidget {
  const PdfRemovePagesScreen({super.key});

  @override
  State<PdfRemovePagesScreen> createState() => _PdfRemovePagesScreenState();
}

class _PdfRemovePagesScreenState extends State<PdfRemovePagesScreen> {
  String? _path;
  String? _name;
  final List<Uint8List> _thumbs = [];
  final Set<int> _sel = {};
  bool _loading = false;
  bool _busy = false;

  Future<void> _pick() async {
    final res = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['pdf'],
    );
    if (res == null || res.files.single.path == null) return;
    setState(() {
      _path = res.files.single.path;
      _name = res.files.single.name;
      _thumbs.clear();
      _sel.clear();
      _loading = true;
    });
    try {
      final bytes = await File(_path!).readAsBytes();
      await for (final page in Printing.raster(bytes, dpi: 36)) {
        final png = await page.toPng();
        if (!mounted) return;
        setState(() => _thumbs.add(png));
      }
    } catch (e) {
      if (mounted) snack(context, 'Pages padikka mudiyala: $e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _remove() async {
    setState(() => _busy = true);
    try {
      final bytes = await File(_path!).readAsBytes();
      final doc = sf.PdfDocument(inputBytes: bytes);
      final order = _sel.toList()..sort((a, b) => b.compareTo(a));
      for (final i in order) {
        doc.pages.removeAt(i);
      }
      final left = doc.pages.count;
      final out = Uint8List.fromList(await doc.save());
      doc.dispose();
      final dir = await pdfDir();
      final file = File(
          '${dir.path}/${_baseOf(_name!)}_edited_${DateTime.now().millisecondsSinceEpoch}.pdf');
      await file.writeAsBytes(out, flush: true);
      if (!mounted) return;
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(
          builder: (_) => InfoResultScreen(
            file: file,
            info: '${_sel.length} page(s) removed, $left page(s) left',
          ),
        ),
      );
    } catch (e) {
      if (mounted) snack(context, 'Remove aagala: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final canRemove = _sel.isNotEmpty && _sel.length < _thumbs.length && !_busy;
    return Scaffold(
      appBar: AppBar(
        title: Text(_name == null
            ? 'Remove Pages'
            : '${_thumbs.length} pages  |  ${_sel.length} selected'),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: (_busy || _loading) ? null : _pick,
        icon: const Icon(Icons.folder_open),
        label: const Text('Select PDF'),
      ),
      body: Column(
        children: [
          if (_loading) const LinearProgressIndicator(),
          Expanded(
            child: _name == null
                ? const Center(child: Text('PDF select pannunga'))
                : GridView.builder(
                    padding: const EdgeInsets.all(10),
                    gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 3,
                      mainAxisSpacing: 10,
                      crossAxisSpacing: 10,
                      childAspectRatio: 0.68,
                    ),
                    itemCount: _thumbs.length,
                    itemBuilder: (_, i) {
                      final sel = _sel.contains(i);
                      return InkWell(
                        onTap: _busy
                            ? null
                            : () => setState(() {
                                  if (sel) {
                                    _sel.remove(i);
                                  } else {
                                    _sel.add(i);
                                  }
                                }),
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            Container(
                              decoration: BoxDecoration(
                                border: Border.all(
                                  color: sel ? Colors.red : Colors.grey,
                                  width: sel ? 3 : 1,
                                ),
                              ),
                              child: Image.memory(_thumbs[i], fit: BoxFit.cover),
                            ),
                            if (sel)
                              Container(
                                color: Colors.red.withOpacity(0.35),
                                child: const Center(
                                  child: Icon(Icons.delete,
                                      color: Colors.white, size: 36),
                                ),
                              ),
                            Positioned(
                              left: 0,
                              bottom: 0,
                              child: Container(
                                color: Colors.black54,
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 6, vertical: 2),
                                child: Text('${i + 1}',
                                    style: const TextStyle(color: Colors.white)),
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 80),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: canRemove ? _remove : null,
                  icon: _busy
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.content_cut),
                  label: Text(_busy
                      ? 'Removing...'
                      : 'Remove ${_sel.length} page(s)'),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}


final List<sf.PdfDocument> _keep = [];

// Copies every page of every PDF into dest (keeps text and images)
Future<void> _mergeInto(sf.PdfDocument dest, List<List<int>> all) async {
  for (final s in _keep) {
    s.dispose();
  }
  _keep.clear();
  dest.pageSettings.margins.all = 0;
  for (final bytes in all) {
    final src = sf.PdfDocument(inputBytes: bytes);
    _keep.add(src);
    for (var i = 0; i < src.pages.count; i++) {
      final sp = src.pages[i];
      dest.pageSettings.size = sp.size;
      final np = dest.pages.add();
      np.graphics.drawPdfTemplate(sp.createTemplate(), Offset.zero);
    }
  }
}
