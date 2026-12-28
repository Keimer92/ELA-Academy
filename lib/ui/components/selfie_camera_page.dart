import 'package:camera/camera.dart';
import 'package:material_ui/material_ui.dart';

import '../../services/avatar_store.dart';
import '../design/app_icons.dart';

/// Abre una cámara dentro de la app (frontal si existe) para tomar un selfie.
/// Devuelve el avatar comprimido como data URI base64, o `null` si se cancela.
///
/// Se usa una pantalla propia en vez de la app de cámara del sistema: así al
/// cancelar/volver se regresa al modal de avatar (no se recrea la actividad) y
/// la foto se guarda sin efecto espejo.
Future<String?> showSelfieCamera(BuildContext context) {
  return Navigator.of(context).push<String>(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => const SelfieCameraPage(),
    ),
  );
}

class SelfieCameraPage extends StatefulWidget {
  const SelfieCameraPage({super.key});

  @override
  State<SelfieCameraPage> createState() => _SelfieCameraPageState();
}

class _SelfieCameraPageState extends State<SelfieCameraPage> {
  CameraController? _controller;
  bool _initializing = true;
  bool _capturing = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _initCamera();
  }

  Future<void> _initCamera() async {
    try {
      final cameras = await availableCameras();
      if (cameras.isEmpty) {
        if (mounted) {
          setState(() {
            _error = 'No se encontró ninguna cámara disponible';
            _initializing = false;
          });
        }
        return;
      }
      final front = cameras.where(
        (c) => c.lensDirection == CameraLensDirection.front,
      );
      final camera = front.isNotEmpty ? front.first : cameras.first;
      final controller = CameraController(
        camera,
        ResolutionPreset.medium,
        enableAudio: false,
      );
      await controller.initialize();
      if (!mounted) {
        await controller.dispose();
        return;
      }
      setState(() {
        _controller = controller;
        _initializing = false;
      });
    } on CameraException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.code == 'CameraAccessDenied' ||
                e.code == 'CameraAccessDeniedWithoutPrompt' ||
                e.code == 'CameraAccessRestricted'
            ? 'Permiso de cámara denegado. Actívalo en Ajustes.'
            : 'No se pudo abrir la cámara';
        _initializing = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = 'No se pudo abrir la cámara';
        _initializing = false;
      });
    }
  }

  Future<void> _capture() async {
    final controller = _controller;
    if (controller == null || _capturing) return;
    setState(() => _capturing = true);
    try {
      final shot = await controller.takePicture();
      final raw = await shot.readAsBytes();
      final encoded = await AvatarStore.encodeAvatarBytes(raw);
      if (!mounted) return;
      Navigator.of(context).pop(encoded);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _capturing = false;
        _error = 'No se pudo tomar la foto';
      });
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (controller != null && _error == null)
              Center(
                child: AspectRatio(
                  aspectRatio: controller.value.aspectRatio,
                  child: Transform.flip(
                    flipX: controller.description.lensDirection ==
                        CameraLensDirection.front,
                    child: CameraPreview(controller),
                  ),
                ),
              )
            else if (_initializing)
              const Center(
                child: CircularProgressIndicator(color: Colors.white),
              )
            else
              Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    _error ?? 'No se pudo abrir la cámara',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white, fontSize: 14),
                  ),
                ),
              ),
            Positioned(
              top: 8,
              left: 8,
              child: IconButton(
                tooltip: 'Volver',
                onPressed: () => Navigator.of(context).pop(),
                icon: const AppIcon(Icons.close_rounded, color: Colors.white),
              ),
            ),
            if (controller != null && _error == null)
              Positioned(
                left: 0,
                right: 0,
                bottom: 24,
                child: Center(
                  child: GestureDetector(
                    onTap: _capture,
                    child: Container(
                      width: 74,
                      height: 74,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white, width: 4),
                        color: Colors.white.withValues(alpha: 0.25),
                      ),
                      child: _capturing
                          ? const Padding(
                              padding: EdgeInsets.all(20),
                              child: CircularProgressIndicator(
                                strokeWidth: 2.5,
                                color: Colors.white,
                              ),
                            )
                          : const AppIcon(
                              Icons.camera_alt_rounded,
                              color: Colors.white,
                              size: 32,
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
