import 'package:flutter/services.dart';

// The LUID distinguishes two adapters of the same model on this boot.
// Keep it in memory only.
typedef RenderGpu = ({String name, int vendor, int device, int high, int low});

Future<RenderGpu?> readRenderGpu() async {
  try {
    final raw = await const MethodChannel('motion_lab/display')
        .invokeMethod<Object?>('renderAdapter')
        .timeout(const Duration(seconds: 1));
    if (raw case {
      'name': final String name,
      'vendor': final int vendor,
      'device': final int device,
      'high': final int high,
      'low': final int low,
    } when name.trim().isNotEmpty) {
      return (
        name: name.trim(),
        vendor: vendor,
        device: device,
        high: high,
        low: low,
      );
    }
  } on Exception {
    // GPU information is optional. Do not substitute the display adapter.
  }
  return null;
}

String gpuStatus(List<RenderGpu?> checks) {
  final known = checks.whereType<RenderGpu>().toSet();
  if (known.length > 1) return 'changed';
  if (known.isEmpty) return 'unknown';
  return checks.contains(null) ? 'incomplete' : 'consistent';
}

Map<String, Object> gpuFields(List<RenderGpu?> checks) {
  final status = gpuStatus(checks);
  final gpu = status == 'consistent' ? checks.first : null;
  String hex(int value) =>
      '0x${value.toRadixString(16).padLeft(4, '0').toUpperCase()}';
  return {
    'render_adapter':
        gpu?.name ?? (status == 'changed' ? 'Changed' : 'Unknown'),
    'render_adapter_status': status,
    if (gpu != null) ...{
      'render_vendor_id': hex(gpu.vendor),
      'render_device_id': hex(gpu.device),
    },
    'render_adapter_before': checks.first?.name ?? 'Unknown',
    for (int i = 1; i < checks.length; i++) ...{
      'render_adapter_after_run_$i': checks[i]?.name ?? 'Unknown',
      'render_adapter_run_${i}_status': gpuStatus([checks[i - 1], checks[i]]),
    },
  };
}
