// ============================================================================
// TEKFIX ERP - SHOP LOGO & SIGNATURE
// The owner picks a logo and a signature image (browse). They are shrunk,
// kept on this device and in the shop's cloud settings
// (shops/{shop}/settings/branding, owner-only write) so the PC and every
// phone print the same bills. The A4 bill shows the logo on top and the
// signature above "Authorised Signatory"; the small receipt shows the logo.
// ============================================================================

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:file_picker/file_picker.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';

import '../firebase_options.dart';
import '../main.dart' show Db, toast;

enum BrandImage { logo, signature }

extension BrandImageX on BrandImage {
  String get settingKey =>
      this == BrandImage.logo ? 'brand_logo_png_b64' : 'brand_signature_png_b64';
  String get cloudField => this == BrandImage.logo ? 'logo' : 'signature';
  int get maxWidth => this == BrandImage.logo ? 600 : 500;
  String get title => this == BrandImage.logo ? 'ലോഗോ (Logo)' : 'സിഗ്നേച്ചർ (Signature)';
}

/// The saved image, or null.
Uint8List? brandImageBytes(BrandImage k) {
  final v = '${Db.settings.get(k.settingKey) ?? ''}';
  if (v.isEmpty) return null;
  try {
    return base64Decode(v);
  } catch (_) {
    return null;
  }
}

/// PNG no wider than [maxWidth] (keeps transparency, e.g. a signature).
Future<Uint8List> shrinkToPng(Uint8List bytes, int maxWidth) async {
  final probe = await ui.instantiateImageCodec(bytes);
  final frame = await probe.getNextFrame();
  final w = frame.image.width;
  frame.image.dispose();
  final codec = w > maxWidth
      ? await ui.instantiateImageCodec(bytes, targetWidth: maxWidth)
      : await ui.instantiateImageCodec(bytes);
  final img = (await codec.getNextFrame()).image;
  final data = await img.toByteData(format: ui.ImageByteFormat.png);
  img.dispose();
  if (data == null) throw const FormatException('Image could not be read');
  return data.buffer.asUint8List();
}

bool _cloud(String shopId) =>
    shopId.isNotEmpty &&
    !DefaultFirebaseOptions.isUatMode &&
    Firebase.apps.isNotEmpty;

DocumentReference<Map<String, dynamic>> _doc(String shopId) =>
    FirebaseFirestore.instance.doc('shops/$shopId/settings/branding');

/// Saves [bytes] as the logo / signature (shrunk). Returns an error message
/// or null.
Future<String?> saveBrandImage(BrandImage k, Uint8List bytes,
    {String shopId = ''}) async {
  Uint8List png;
  try {
    png = await shrinkToPng(bytes, k.maxWidth);
  } catch (_) {
    return 'ഈ ഫയൽ ഒരു ചിത്രമല്ല (PNG / JPG തിരഞ്ഞെടുക്കുക)';
  }
  if (png.length > 700 * 1024) {
    return 'ചിത്രം വളരെ വലുതാണ്. ചെറിയ ചിത്രം തിരഞ്ഞെടുക്കുക.';
  }
  final b64 = base64Encode(png);
  await Db.settings.put(k.settingKey, b64);
  if (_cloud(shopId)) {
    try {
      await _doc(shopId).set({
        k.cloudField: b64,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    } catch (e) {
      return 'ഈ ഉപകരണത്തിൽ സേവ് ചെയ്തു, പക്ഷേ ക്ലൗഡിൽ ആയില്ല (ഉടമ ലോഗിൻ വേണം): $e';
    }
  }
  await Db.logAction(
      action: 'Shop ${k.cloudField} updated',
      entity: 'Settings',
      newValue: {'bytes': png.length});
  return null;
}

Future<void> removeBrandImage(BrandImage k, {String shopId = ''}) async {
  await Db.settings.delete(k.settingKey);
  if (_cloud(shopId)) {
    try {
      await _doc(shopId).set({
        k.cloudField: FieldValue.delete(),
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    } catch (_) {}
  }
}

/// Copies the shop's logo / signature from the cloud to this device.
Future<void> syncBrandingFromCloud(String shopId) async {
  if (!_cloud(shopId)) return;
  try {
    final snap = await _doc(shopId).get().timeout(const Duration(seconds: 8));
    final d = snap.data() ?? const {};
    for (final k in BrandImage.values) {
      final v = '${d[k.cloudField] ?? ''}';
      if (v.isEmpty) {
        if (snap.exists) await Db.settings.delete(k.settingKey);
      } else if (v != Db.settings.get(k.settingKey)) {
        await Db.settings.put(k.settingKey, v);
      }
    }
  } catch (e) {
    debugPrint('syncBrandingFromCloud: $e');
  }
}

/// Settings card: logo and signature slots with Browse / Remove.
class ShopBrandingCard extends StatefulWidget {
  final String shopId;
  const ShopBrandingCard({super.key, required this.shopId});

  @override
  State<ShopBrandingCard> createState() => _ShopBrandingCardState();
}

class _ShopBrandingCardState extends State<ShopBrandingCard> {
  final _busy = <BrandImage>{};

  @override
  void initState() {
    super.initState();
    syncBrandingFromCloud(widget.shopId).then((_) {
      if (mounted) setState(() {});
    });
  }

  Future<void> _browse(BrandImage k) async {
    final res = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['png', 'jpg', 'jpeg', 'webp'],
      withData: true,
    );
    if (res == null || res.files.isEmpty) return;
    final f = res.files.first;
    final bytes = f.bytes ??
        (f.path != null ? await File(f.path!).readAsBytes() : null);
    if (bytes == null) return;
    setState(() => _busy.add(k));
    final err = await saveBrandImage(k, bytes, shopId: widget.shopId);
    if (!mounted) return;
    setState(() => _busy.remove(k));
    toast(context, err ?? '${k.title} സേവ് ചെയ്തു ✓', error: err != null);
  }

  Future<void> _remove(BrandImage k) async {
    await removeBrandImage(k, shopId: widget.shopId);
    if (mounted) setState(() {});
  }

  Widget _slot(BrandImage k) {
    final bytes = brandImageBytes(k);
    final busy = _busy.contains(k);
    return Expanded(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(k.title, style: const TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(height: 6),
        Container(
          key: ValueKey('brand-preview-${k.name}'),
          height: 90,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            // Light background: signatures are usually dark ink.
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Colors.grey.shade400),
          ),
          padding: const EdgeInsets.all(8),
          child: busy
              ? const CircularProgressIndicator()
              : bytes == null
                  ? Text(
                      k == BrandImage.logo ? 'ലോഗോ ഇല്ല' : 'സിഗ്നേച്ചർ ഇല്ല',
                      style: TextStyle(color: Colors.grey.shade600))
                  : Image.memory(bytes, fit: BoxFit.contain),
        ),
        const SizedBox(height: 6),
        Wrap(spacing: 6, runSpacing: 4, children: [
          FilledButton.tonalIcon(
            key: ValueKey('brand-browse-${k.name}'),
            onPressed: busy ? null : () => _browse(k),
            icon: const Icon(Icons.upload_file_rounded, size: 18),
            label: const Text('ബ്രൗസ് ചെയ്യുക'),
          ),
          if (bytes != null)
            TextButton.icon(
              key: ValueKey('brand-remove-${k.name}'),
              onPressed: busy ? null : () => _remove(k),
              icon: const Icon(Icons.delete_outline_rounded, size: 18),
              label: const Text('നീക്കുക'),
            ),
        ]),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text(
            'ബില്ലിൽ വരും: ലോഗോ മുകളിൽ, സിഗ്നേച്ചർ "Authorised Signatory" ന് മുകളിൽ. PNG / JPG. സിഗ്നേച്ചറിന് വെള്ള അല്ലെങ്കിൽ ട്രാൻസ്പരന്റ് ബാക്ക്ഗ്രൗണ്ട് നല്ലത്.',
            style: TextStyle(fontSize: 12.5),
          ),
          const SizedBox(height: 12),
          LayoutBuilder(builder: (context, c) {
            final slots = [_slot(BrandImage.logo), _slot(BrandImage.signature)];
            if (c.maxWidth >= 420) {
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [slots[0], const SizedBox(width: 14), slots[1]],
              );
            }
            return Column(children: [
              Row(children: [slots[0]]),
              const SizedBox(height: 14),
              Row(children: [slots[1]]),
            ]);
          }),
        ]),
      ),
    );
  }
}
