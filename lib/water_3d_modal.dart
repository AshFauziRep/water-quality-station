import 'package:flutter/material.dart';
import 'dart:html' as html;
import 'dart:ui_web' as ui_web;

class Water3DModal extends StatefulWidget {
  const Water3DModal({super.key});

  @override
  State<Water3DModal> createState() => _Water3DModalState();
}

class _Water3DModalState extends State<Water3DModal> {
  final String _viewId = 'water-station-3d-${DateTime.now().millisecondsSinceEpoch}';

  @override
  void initState() {
    super.initState();
    // Register the local web/station_3d.html inside an iframe
    ui_web.platformViewRegistry.registerViewFactory(
      _viewId,
      (int viewId) => html.IFrameElement()
        ..src = 'station_3d.html'
        ..style.border = 'none'
        ..style.width = '100%'
        ..style.height = '100%',
    );
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      insetPadding: const EdgeInsets.all(20),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      clipBehavior: Clip.antiAlias,
      child: SizedBox(
        width: 960,
        height: 600,
        child: Column(
          children: [
            // Header bar
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              color: const Color(0xFF0F172A),
              child: Row(
                children: [
                  const Icon(Icons.water_drop, color: Colors.lightBlueAccent, size: 20),
                  const SizedBox(width: 8),
                  const Text(
                    'Live 3D Water Station & Shut-Off Valve',
                    style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
                  ),
                  const Spacer(),
                  IconButton(
                    icon: const Icon(Icons.close, color: Colors.white),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
            // Live 3D Three.js view
            Expanded(
              child: HtmlElementView(viewType: _viewId),
            ),
          ],
        ),
      ),
    );
  }
}