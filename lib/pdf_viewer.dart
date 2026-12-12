import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' show Size;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';
import 'package:printing/printing.dart' show Printing;
import 'package:share_plus/share_plus.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;

import 'main.dart';

// PDFs and images open inside the app; other files open in another app
Future<void> openInApp(BuildContext context, File file) async {
  final p = file.path.toLowerCase();
  if (p.endsWith('.pdf')) {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => PdfViewerScreen(file: file)),
    );
  } else if (p.endsWith('.png') || p.endsWith('.jpg') || p.endsWith('.jpeg')) {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => ImageViewerScreen(file: file)),
    );
  } else {
    await OpenFilex.open(file.path);
  }
}

// Home tile: pick any PDF from the phone and view it
Future<void> pickAndViewPdf(BuildContext context) async {
  final res = await FilePicker.platform.pickFiles(
    type: FileType.custom,
    allowedExtensions: ['pdf'],
  );
  if (res == null || res.files.single.path == null) return;
  if (!context.mounted) return;
  Navigator.push(
    context,
    MaterialPageRoute(
      builder: (_) => PdfViewerScreen(file: File(res.files.single.path!)),
    ),
  );
}

class PdfViewerScreen extends StatefulWidget {
  final File file;
  const PdfViewerScreen({super.key, required this.file});

  @override
  State<PdfViewerScreen> createState() => _PdfViewerScreenState();
}

class _PdfViewerScreenState extends State<PdfViewerScreen> {
  Uint8List? _bytes;
  List<Size> _sizes = [];
  String? _error;
  double _zoom = 1.0;
  int _current = 1;
  final ScrollController _ctrl = ScrollController();
  final Map<int, Uint8List> _cache = {};
  final Map<int, Future<Uint8List?>> _pending = {};
  static const double _dpi = 130;

  @override
  void initState() {
    super.initState();
    _ctrl.addListener(_onScroll);
    _load();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final bytes = await widget.file.readAsBytes();
      final doc = sf.PdfDocument(inputBytes: bytes);
      final sizes = <Size>[
        for (var i = 0; i < doc.pages.count; i++) doc.pages[i].size,
      ];
      doc.dispose();
      if (!mounted) return;
      setState(() {
        _bytes = bytes;
        _sizes = sizes;
      });
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  double _pageWidth(BuildContext context) =>
      (MediaQuery.of(context).size.width - 16) * _zoom;

  void _onScroll() {
    if (_sizes.isEmpty || !_ctrl.hasClients || !mounted) return;
    final w = _pageWidth(context);
    final h = w * _sizes.first.height / _sizes.first.width + 10;
    final idx = ((_ctrl.offset + 40) / h).floor() + 1;
    final c = idx.clamp(1, _sizes.length).toInt();
    if (c != _current) setState(() => _current = c);
  }

  Future<Uint8List?> _page(int i) {
    final cached = _cache[i];
    if (cached != null) return Future.value(cached);
    return _pending[i] ??= () async {
      try {
        final r = await Printing.raster(_bytes!, pages: [i], dpi: _dpi).first;
        final png = await r.toPng();
        _cache[i] = png;
        if (_cache.length > 14) {
          final far = _cache.keys
              .where((k) => (k - (_current - 1)).abs() > 6)
              .toList();
          for (final k in far) {
            _cache.remove(k);
          }
        }
        return png;
      } catch (_) {
        return null;
      } finally {
        _pending.remove(i);
      }
    }();
  }

  Widget _pageTile(int i, double w) {
    final s = _sizes[i];
    final h = w * s.height / s.width;
    final cached = _cache[i];
    return Container(
      width: w,
      height: h,
      margin: const EdgeInsets.only(bottom: 10),
      decoration: const BoxDecoration(
        color: Colors.white,
        boxShadow: [BoxShadow(blurRadius: 4, color: Colors.black26)],
      ),
      child: cached != null
          ? Image.memory(cached, fit: BoxFit.fill, gaplessPlayback: true)
          : FutureBuilder<Uint8List?>(
              future: _page(i),
              builder: (_, snap) {
                if (snap.connectionState != ConnectionState.done) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (snap.data == null) {
                  return const Center(child: Text('Page load aagala'));
                }
                return Image.memory(snap.data!,
                    fit: BoxFit.fill, gaplessPlayback: true);
              },
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final w = _pageWidth(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.file.path.split('/').last,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 15)),
        actions: [
          IconButton(
            icon: const Icon(Icons.zoom_out),
            onPressed: _zoom > 1
                ? () => setState(
                    () => _zoom = (_zoom - 0.5).clamp(1.0, 4.0).toDouble())
                : null,
          ),
          IconButton(
            icon: const Icon(Icons.zoom_in),
            onPressed: _zoom < 4
                ? () => setState(
                    () => _zoom = (_zoom + 0.5).clamp(1.0, 4.0).toDouble())
                : null,
          ),
          IconButton(
            icon: const Icon(Icons.save_alt),
            onPressed: () => saveToPhone(context, widget.file),
          ),
          IconButton(
            icon: const Icon(Icons.share),
            onPressed: () => Share.shareXFiles([XFile(widget.file.path)]),
          ),
        ],
      ),
      backgroundColor: Colors.grey.shade300,
      body: _error != null
          ? Center(child: Text('PDF open aagala: $_error'))
          : _bytes == null
              ? const Center(child: CircularProgressIndicator())
              : Stack(
                  children: [
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: SizedBox(
                        width: w + 16,
                        child: ListView.builder(
                          controller: _ctrl,
                          padding: const EdgeInsets.all(8),
                          itemCount: _sizes.length,
                          itemBuilder: (_, i) => _pageTile(i, w),
                        ),
                      ),
                    ),
                    Positioned(
                      bottom: 16,
                      right: 16,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 6),
                        decoration: BoxDecoration(
                          color: Colors.black87,
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Text('$_current / ${_sizes.length}',
                            style: const TextStyle(color: Colors.white)),
                      ),
                    ),
                  ],
                ),
    );
  }
}

class ImageViewerScreen extends StatelessWidget {
  final File file;
  const ImageViewerScreen({super.key, required this.file});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(file.path.split('/').last,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 15)),
        actions: [
          IconButton(
            icon: const Icon(Icons.save_alt),
            onPressed: () => saveToPhone(context, file),
          ),
          IconButton(
            icon: const Icon(Icons.share),
            onPressed: () => Share.shareXFiles([XFile(file.path)]),
          ),
        ],
      ),
      backgroundColor: Colors.black,
      body: InteractiveViewer(
        minScale: 1,
        maxScale: 6,
        child: Center(child: Image.file(file)),
      ),
    );
  }
}
