import 'dart:io';

import 'package:cunning_document_scanner/cunning_document_scanner.dart';
import 'package:flutter/material.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:share_plus/share_plus.dart';

void main() => runApp(const ScanApp());

class ScanApp extends StatelessWidget {
  const ScanApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Scan',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorSchemeSeed: Colors.indigo,
        useMaterial3: true,
        brightness: Brightness.light,
      ),
      home: const HomeScreen(),
    );
  }
}

// =========================================================================
// Export / compression helper
// =========================================================================

enum ExportFormat { pdf, jpeg, png }

class ExportService {
  static Future<File> compressImage(
    String srcPath, {
    required int index,
    required CompressFormat format,
  }) async {
    final dir = await getTemporaryDirectory();
    final ext = format == CompressFormat.jpeg ? 'jpg' : 'png';
    final ts = DateTime.now().millisecondsSinceEpoch;
    final out = '${dir.path}/scan_${ts}_$index.$ext';

    final result = await FlutterImageCompress.compressAndGetFile(
      srcPath,
      out,
      quality: format == CompressFormat.jpeg ? 70 : 100,
      minWidth: 1600,
      minHeight: 1600,
      format: format,
    );
    if (result == null) {
      throw Exception('Échec de la compression de $srcPath');
    }
    return File(result.path);
  }

  static Future<List<File>> compressAll(
    List<String> paths,
    CompressFormat format,
  ) async {
    final futures = <Future<File>>[];
    for (var i = 0; i < paths.length; i++) {
      futures.add(compressImage(paths[i], index: i, format: format));
    }
    return Future.wait(futures);
  }

  static Future<File> buildPdf(List<String> pagePaths) async {
    final doc = pw.Document();
    for (var i = 0; i < pagePaths.length; i++) {
      final compressed = await compressImage(
        pagePaths[i],
        index: i,
        format: CompressFormat.jpeg,
      );
      final bytes = await compressed.readAsBytes();
      final image = pw.MemoryImage(bytes);
      doc.addPage(
        pw.Page(
          pageFormat: PdfPageFormat.a4,
          margin: const pw.EdgeInsets.all(16),
          build: (ctx) => pw.Center(
            child: pw.Image(image, fit: pw.BoxFit.contain),
          ),
        ),
      );
    }
    final dir = await getTemporaryDirectory();
    final ts = DateTime.now().millisecondsSinceEpoch;
    final file = File('${dir.path}/scan_$ts.pdf');
    await file.writeAsBytes(await doc.save());
    return file;
  }
}

// =========================================================================
// Share sheet (reused by HomeScreen and ViewerScreen)
// =========================================================================

Future<void> showShareSheet(BuildContext context, List<String> paths) async {
  if (paths.isEmpty) return;

  final choice = await showModalBottomSheet<ExportFormat>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                'Partager au format',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
              ),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.picture_as_pdf_outlined),
            title: Text(
              paths.length > 1
                  ? 'PDF (${paths.length} pages)'
                  : 'PDF',
            ),
            subtitle: const Text('Document unique, léger'),
            onTap: () => Navigator.of(ctx).pop(ExportFormat.pdf),
          ),
          ListTile(
            leading: const Icon(Icons.image_outlined),
            title: const Text('JPEG compressé'),
            subtitle: const Text('~200 Ko par page'),
            onTap: () => Navigator.of(ctx).pop(ExportFormat.jpeg),
          ),
          ListTile(
            leading: const Icon(Icons.photo_outlined),
            title: const Text('PNG'),
            subtitle: const Text('Sans perte, un peu plus lourd'),
            onTap: () => Navigator.of(ctx).pop(ExportFormat.png),
          ),
          const SizedBox(height: 8),
        ],
      ),
    ),
  );

  if (choice == null || !context.mounted) return;

  // Spinner pendant la génération
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => const Center(child: CircularProgressIndicator()),
  );

  try {
    final files = <XFile>[];
    String? subject;

    switch (choice) {
      case ExportFormat.pdf:
        final pdf = await ExportService.buildPdf(paths);
        files.add(XFile(pdf.path, mimeType: 'application/pdf'));
        subject = 'Scan.pdf';
        break;
      case ExportFormat.jpeg:
        final results =
            await ExportService.compressAll(paths, CompressFormat.jpeg);
        files.addAll(
          results.map((f) => XFile(f.path, mimeType: 'image/jpeg')),
        );
        subject = 'Scans';
        break;
      case ExportFormat.png:
        final results =
            await ExportService.compressAll(paths, CompressFormat.png);
        files.addAll(
          results.map((f) => XFile(f.path, mimeType: 'image/png')),
        );
        subject = 'Scans';
        break;
    }

    if (!context.mounted) return;
    Navigator.of(context).pop(); // fermer le spinner

    await Share.shareXFiles(files, subject: subject);
  } catch (e) {
    if (!context.mounted) return;
    Navigator.of(context).pop(); // fermer le spinner
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Erreur lors du partage : $e')),
    );
  }
}

// =========================================================================
// Home screen
// =========================================================================

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final List<String> _pages = [];

  Future<void> _scan() async {
    try {
      final pictures = await CunningDocumentScanner.getPictures() ?? [];
      if (!mounted) return;
      if (pictures.isNotEmpty) {
        setState(() => _pages.addAll(pictures));
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Erreur lors du scan : $e')),
      );
    }
  }

  void _openPage(int index) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ViewerScreen(path: _pages[index]),
      ),
    );
  }

  void _deletePage(int index) {
    setState(() => _pages.removeAt(index));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Mes scans'),
        centerTitle: true,
        actions: [
          if (_pages.isNotEmpty)
            IconButton(
              icon: const Icon(Icons.ios_share),
              tooltip: 'Partager',
              onPressed: () => showShareSheet(context, _pages),
            ),
        ],
      ),
      body: _pages.isEmpty
          ? const _EmptyState()
          : GridView.builder(
              padding: const EdgeInsets.all(12),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                crossAxisSpacing: 12,
                mainAxisSpacing: 12,
                childAspectRatio: 0.72,
              ),
              itemCount: _pages.length,
              itemBuilder: (context, i) => _PageTile(
                path: _pages[i],
                index: i + 1,
                onTap: () => _openPage(i),
                onDelete: () => _deletePage(i),
              ),
            ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _scan,
        icon: const Icon(Icons.document_scanner_outlined),
        label: const Text('Scanner'),
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.description_outlined,
            size: 96,
            color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.4),
          ),
          const SizedBox(height: 16),
          const Text(
            'Aucun document',
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          const Text(
            'Appuyez sur Scanner pour numériser\nvotre premier document.',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.black54),
          ),
        ],
      ),
    );
  }
}

class _PageTile extends StatelessWidget {
  const _PageTile({
    required this.path,
    required this.index,
    required this.onTap,
    required this.onDelete,
  });

  final String path;
  final int index;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Stack(
          children: [
            Positioned.fill(
              child: Image.file(
                File(path),
                fit: BoxFit.cover,
              ),
            ),
            Positioned(
              left: 8,
              bottom: 8,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.6),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  'Page $index',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ),
            Positioned(
              top: 4,
              right: 4,
              child: Material(
                color: Colors.black.withValues(alpha: 0.6),
                shape: const CircleBorder(),
                child: IconButton(
                  icon: const Icon(Icons.close, color: Colors.white, size: 18),
                  onPressed: onDelete,
                  tooltip: 'Supprimer',
                  visualDensity: VisualDensity.compact,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// =========================================================================
// Viewer screen
// =========================================================================

class ViewerScreen extends StatelessWidget {
  const ViewerScreen({super.key, required this.path});

  final String path;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: const Text('Aperçu'),
        actions: [
          IconButton(
            icon: const Icon(Icons.ios_share),
            tooltip: 'Partager',
            onPressed: () => showShareSheet(context, [path]),
          ),
        ],
      ),
      body: Center(
        child: InteractiveViewer(
          minScale: 1,
          maxScale: 5,
          child: Image.file(File(path)),
        ),
      ),
    );
  }
}
