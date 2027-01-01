import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import 'preview/download_png.dart';
import 'preview/preview_registry.dart';
import 'ui/theme.dart';

/// preview entrypoint. Run with:
///   flutter run -d web-server -t lib/main_preview.dart --web-port 8080
/// Production main.dart is untouched.
void main() => runApp(const PreviewApp());

class DeviceSize {
  const DeviceSize(this.name, this.size);
  final String name;
  final Size size;
}

const devices = <DeviceSize>[
  DeviceSize('Redmi Note 13 Pro · 393×873', Size(393, 873)),
  DeviceSize('Small phone · 360×640', Size(360, 640)),
  DeviceSize('Pixel · 412×915', Size(412, 915)),
  DeviceSize('Tablet · 800×1280', Size(800, 1280)),
];

class PreviewApp extends StatefulWidget {
  const PreviewApp({super.key});

  @override
  State<PreviewApp> createState() => _PreviewAppState();
}

class _PreviewAppState extends State<PreviewApp> {
  // The VS Code extension deep-links a screen with ?screen=<name>.
  int _screen = () {
    final wanted = Uri.base.queryParameters['screen'];
    final i = previewRegistry.indexWhere((e) => e.name == wanted);
    return i < 0 ? 0 : i;
  }();
  int _device = 0;
  bool _dark = true;
  double _textScale = 1.0;
  bool _allDevices = false;
  final _shotKey = GlobalKey();

  Future<void> _screenshot() async {
    final boundary =
        _shotKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    if (boundary == null) return;
    final image = await boundary.toImage(pixelRatio: 2);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    if (data == null || !mounted) return;
    final name = previewRegistry[_screen].name
        .replaceAll(RegExp(r'[^A-Za-z0-9]+'), '-')
        .toLowerCase();
    final ok = downloadPng(data.buffer.asUint8List(), 'peek-$name.png');
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(ok
          ? 'Screenshot downloaded: peek-$name.png'
          : 'Screenshot captured (download works in the web preview).'),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final device = devices[_device];
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(useMaterial3: true, colorSchemeSeed: Colors.teal),
      home: Scaffold(
        appBar: AppBar(title: const Text('Flutter UI Peek — Mm Cut preview')),
        body: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 280,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  const Text('Screen (manual register)'),
                  RadioGroup<int>(
                    groupValue: _screen,
                    onChanged: (v) => setState(() => _screen = v!),
                    child: Column(
                      children: [
                        for (var i = 0; i < previewRegistry.length; i++)
                          RadioListTile<int>(
                            value: i,
                            title: Text(previewRegistry[i].name),
                          ),
                      ],
                    ),
                  ),
                  const Divider(),
                  const Text('Device'),
                  DropdownButton<int>(
                    value: _device,
                    isExpanded: true,
                    items: [
                      for (var i = 0; i < devices.length; i++)
                        DropdownMenuItem(value: i, child: Text(devices[i].name)),
                    ],
                    onChanged: (v) => setState(() => _device = v!),
                  ),
                  SwitchListTile(
                    value: _dark,
                    onChanged: (v) => setState(() => _dark = v),
                    title: const Text('Dark theme'),
                  ),
                  Text('Text scale ${_textScale.toStringAsFixed(1)}x'),
                  Slider(
                    value: _textScale,
                    min: 0.8,
                    max: 2.0,
                    divisions: 12,
                    onChanged: (v) => setState(() => _textScale = v),
                  ),
                  SwitchListTile(
                    value: _allDevices,
                    onChanged: (v) => setState(() => _allDevices = v),
                    title: const Text('All devices'),
                  ),
                  FilledButton.icon(
                    onPressed: _screenshot,
                    icon: const Icon(Icons.photo_camera_outlined),
                    label: const Text('Screenshot PNG'),
                  ),
                  const SizedBox(height: 12),
                  const Card(
                    child: Padding(
                      padding: EdgeInsets.all(12),
                      child: Text(
                        'Overflow = yellow/black stripes on the edge '
                        'that ran out of room (debug preview). Try '
                        'Small phone + text scale 2.0x to hunt it.\n\n'
                        'Preview only. Native plugins need mocks; '
                        'final test on a real phone.',
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const VerticalDivider(width: 1),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: _allDevices
                    ? Wrap(
                        spacing: 24,
                        runSpacing: 24,
                        children: [
                          for (final d in devices)
                            Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(d.name),
                                const SizedBox(height: 8),
                                _PhoneFrame(
                                  size: d.size,
                                  dark: _dark,
                                  textScale: _textScale,
                                  child: Builder(
                                      builder: previewRegistry[_screen].builder),
                                ),
                              ],
                            ),
                        ],
                      )
                    : Center(
                        child: RepaintBoundary(
                          key: _shotKey,
                          child: _PhoneFrame(
                            size: device.size,
                            dark: _dark,
                            textScale: _textScale,
                            child: Builder(
                                builder: previewRegistry[_screen].builder),
                          ),
                        ),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PhoneFrame extends StatelessWidget {
  const _PhoneFrame({
    required this.size,
    required this.dark,
    required this.textScale,
    required this.child,
  });

  final Size size;
  final bool dark;
  final double textScale;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size.width + 24,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.black,
        borderRadius: BorderRadius.circular(40),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(30),
        child: SizedBox(
          width: size.width,
          height: size.height,
          child: MediaQuery(
            data: MediaQueryData(
              size: size,
              textScaler: TextScaler.linear(textScale),
              platformBrightness: dark ? Brightness.dark : Brightness.light,
              padding: const EdgeInsets.only(top: 24),
            ),
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: MmCutTheme.light(),
              darkTheme: MmCutTheme.dark(),
              themeMode: dark ? ThemeMode.dark : ThemeMode.light,
              home: child,
            ),
          ),
        ),
      ),
    );
  }
}
