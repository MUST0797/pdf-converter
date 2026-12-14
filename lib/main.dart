import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:share_plus/share_plus.dart';

import 'office_tools.dart';
import 'pdf_image.dart';
import 'pdf_to_docx.dart';
import 'pdf_tools.dart';
import 'pdf_viewer.dart';
import 'ads.dart';
export 'ads.dart';

void main() => runApp(const PdfApp());

class PdfApp extends StatelessWidget {
  const PdfApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'PDF Converter - Easy Convert',
      debugShowCheckedModeBanner: false,
      builder: (context, child) => Column(
        children: [
          Expanded(child: child ?? const SizedBox()),
          const BannerAdBox(),
        ],
      ),
      theme: ThemeData(
        colorSchemeSeed: Colors.red,
        useMaterial3: true,
      ),
      home: const HomeScreen(),
    );
  }
}

// ---------- Helpers ----------

Future<Directory> pdfDir() async {
  final base = await getApplicationDocumentsDirectory();
  final dir = Directory('${base.path}/PDFs');
  if (!await dir.exists()) await dir.create(recursive: true);
  return dir;
}

Future<Uint8List> toPngBytes(Uint8List bytes) async {
  final image = await decodeImageFromList(bytes);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  return data!.buffer.asUint8List();
}

Future<File> imagesToPdf(List<String> paths) async {
  final doc = pw.Document();
  for (final p in paths) {
    var bytes = await File(p).readAsBytes();
    final ext = p.toLowerCase().split('.').last;
    // pdf package supports jpg/png only; convert others (webp etc.) to png
    if (ext != 'jpg' && ext != 'jpeg' && ext != 'png') {
      bytes = await toPngBytes(bytes);
    }
    final img = pw.MemoryImage(bytes);
    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(16),
        build: (_) => pw.Center(
          child: pw.Image(img, fit: pw.BoxFit.contain),
        ),
      ),
    );
  }
  final dir = await pdfDir();
  final file =
      File('${dir.path}/Images_${DateTime.now().millisecondsSinceEpoch}.pdf');
  await file.writeAsBytes(await doc.save());
  return file;
}

Future<File> textToPdf(String text, String baseName) async {
  final doc = pw.Document();
  final lines = text.replaceAll('\r\n', '\n').split('\n');
  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(32),
      maxPages: 2000,
      build: (_) => lines
          .map((l) => pw.Text(l.isEmpty ? ' ' : l,
              style: const pw.TextStyle(fontSize: 12)))
          .toList(),
    ),
  );
  final dir = await pdfDir();
  final file = File(
      '${dir.path}/${baseName}_${DateTime.now().millisecondsSinceEpoch}.pdf');
  await file.writeAsBytes(await doc.save());
  return file;
}

void snack(BuildContext c, String msg) {
  ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text(msg)));
}

// Opens the phone Save-as dialog (choose folder + rename)
Future<void> saveToPhone(BuildContext context, File file) async {
  try {
    final bytes = await file.readAsBytes();
    final out = await FilePicker.platform.saveFile(
      dialogTitle: 'Save file',
      fileName: file.path.split('/').last,
      bytes: bytes,
    );
    if (!context.mounted) return;
    snack(context, out == null ? 'Save cancel aachu' : 'Saved ✅');
  } catch (e) {
    if (context.mounted) snack(context, 'Save aagala: $e');
  }
}

// ---------- Home ----------

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final items = <_Tool>[
      _Tool('Image → PDF', Icons.image, true,
          () => _go(context, const ImageToPdfScreen())),
      _Tool('TXT → PDF', Icons.text_snippet, true,
          () => _go(context, const TxtToPdfScreen())),
      _Tool(
          'DOCX → PDF',
          Icons.description,
          true,
          () => _go(
              context,
              SinglePickScreen(
                  title: 'DOCX → PDF',
                  extension: 'docx',
                  icon: Icons.description,
                  onConvert: docxToPdf))),
      _Tool(
          'PDF → DOCX',
          Icons.picture_as_pdf,
          true,
          () => _go(
              context,
              SinglePickScreen(
                  title: 'PDF → DOCX',
                  extension: 'pdf',
                  icon: Icons.picture_as_pdf,
                  onConvert: pdfToDocx))),
      _Tool('PDF → Image', Icons.photo_library, true,
          () => _go(context, const PdfToImageScreen())),
      _Tool('Compress PDF', Icons.compress, true,
          () => _go(context, const PdfCompressScreen())),
      _Tool('Merge PDF', Icons.merge_type, true,
          () => _go(context, const PdfMergeScreen())),
      _Tool('Remove Pages', Icons.content_cut, true,
          () => _go(context, const PdfRemovePagesScreen())),
      _Tool('View PDF', Icons.visibility, true,
          () => pickAndViewPdf(context)),
    ];
    final w = MediaQuery.of(context).size.width;
    const tile = 116.0;
    const gap = 14.0;
    final pad = ((w - tile * 2 - gap) / 2).clamp(12.0, 200.0).toDouble();
    return Scaffold(
      appBar: AppBar(
        title: const Text('PDF Converter - Easy Convert',
            style: TextStyle(fontSize: 18)),
        actions: [
          IconButton(
            icon: const Icon(Icons.folder),
            tooltip: 'My Files',
            onPressed: () => _go(context, const MyFilesScreen()),
          ),
        ],
      ),
      body: GridView.count(
        padding: EdgeInsets.symmetric(horizontal: pad, vertical: 16),
        crossAxisCount: 2,
        mainAxisSpacing: gap,
        crossAxisSpacing: gap,
        childAspectRatio: 1.1,
        children: [
          for (var i = 0; i < items.length; i++)
            _ToolCard(items[i], _tileColors[i % _tileColors.length]),
        ],
      ),
    );
  }

  void _go(BuildContext c, Widget w) =>
      Navigator.push(c, MaterialPageRoute(builder: (_) => w));
}

class _Tool {
  final String title;
  final IconData icon;
  final bool ready;
  final VoidCallback? onTap;
  _Tool(this.title, this.icon, this.ready, this.onTap);
}

const _tileColors = <Color>[
  Color(0xFFEF6C00), // Image -> PDF  (orange)
  Color(0xFF1E88E5), // TXT -> PDF    (blue)
  Color(0xFF3949AB), // DOCX -> PDF   (indigo)
  Color(0xFF00897B), // PDF -> DOCX   (teal)
  Color(0xFF8E24AA), // PDF -> Image  (purple)
  Color(0xFF43A047), // Compress      (green)
  Color(0xFFD81B60), // Merge         (pink)
  Color(0xFFE53935), // Remove Pages  (red)
  Color(0xFF00ACC1), // View PDF      (cyan)
];

class _ToolCard extends StatelessWidget {
  final _Tool tool;
  final Color color;
  const _ToolCard(this.tool, this.color);

  @override
  Widget build(BuildContext context) {
    final bg = Color.alphaBlend(color.withOpacity(0.16), Colors.white);
    return Card(
      color: bg,
      elevation: 1,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: tool.ready
            ? tool.onTap
            : () => snack(context, 'Coming soon'),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(tool.icon, size: 28, color: color),
            const SizedBox(height: 6),
            Text(tool.title,
                textAlign: TextAlign.center,
                style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 12,
                    color: Colors.black87)),
            if (!tool.ready)
              const Padding(
                padding: EdgeInsets.only(top: 4),
                child: Text('Coming soon', style: TextStyle(fontSize: 12)),
              ),
          ],
        ),
      ),
    );
  }
}

// ---------- Image -> PDF ----------

class ImageToPdfScreen extends StatefulWidget {
  const ImageToPdfScreen({super.key});

  @override
  State<ImageToPdfScreen> createState() => _ImageToPdfScreenState();
}

class _ImageToPdfScreenState extends State<ImageToPdfScreen> {
  final List<String> _paths = [];
  bool _busy = false;

  Future<void> _pick() async {
    final res = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['jpg', 'jpeg', 'png', 'webp', 'bmp', 'gif'],
      allowMultiple: true,
    );
    if (res == null) return;
    setState(() {
      for (final f in res.files) {
        if (f.path != null) _paths.add(f.path!);
      }
    });
  }

  Future<void> _convert() async {
    setState(() => _busy = true);
    try {
      final file = await imagesToPdf(_paths);
      if (!mounted) return;
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (_) => ResultScreen(file: file)),
      );
    } catch (e) {
      if (mounted) snack(context, 'Convert aagala: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Image → PDF')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _busy ? null : _pick,
        icon: const Icon(Icons.add_photo_alternate),
        label: const Text('Add images'),
      ),
      body: Column(
        children: [
          Expanded(
            child: _paths.isEmpty
                ? const Center(child: Text('Images select pannunga'))
                : ReorderableListView.builder(
                    itemCount: _paths.length,
                    onReorder: (o, n) {
                      setState(() {
                        if (n > o) n--;
                        _paths.insert(n, _paths.removeAt(o));
                      });
                    },
                    itemBuilder: (_, i) => ListTile(
                      key: ValueKey('${_paths[i]}_$i'),
                      leading: Image.file(File(_paths[i]),
                          width: 48, height: 48, fit: BoxFit.cover),
                      title: Text(_paths[i].
