// Service job: device photos taken at intake (proof of existing damage) and
// the customer's data-loss consent. Firebase Storage is not set up on the
// project, so each photo (compressed to ~100KB) is one Firestore doc under
// shops/{shop}/services/_job_photos/photos/{id}: covered by the existing
// services rule, never pulled into Hive by SyncEngine (subcollection), and
// queued offline by Firestore. The job keeps the doc ids in 'photos'.
import 'dart:io' show Platform;
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../auth/auth_controller.dart';
import '../main.dart' show Db, toast;

const kMaxJobPhotos = 4; // front, back, left, right (job sheet slots)
const kDataLossConsentText =
    'റിപ്പയർ സമയത്ത് ഫോണിലെ ഡാറ്റ (ഫോട്ടോ, കോൺടാക്റ്റ്) നഷ്ടപ്പെടാം; അതിന് കട ഉത്തരവാദിയല്ല എന്ന് കസ്റ്റമർ സമ്മതിച്ചു';

List<String> jobPhotos(Map? job) => [
      for (final p in (job?['photos'] as List?) ?? const [])
        if ('$p'.isNotEmpty) '$p'
    ];

CollectionReference<Map<String, dynamic>> _photoCol() {
  final a = AuthController.instance.shopId.trim();
  final shop = a.isNotEmpty ? a : Db.setting('shop_id', 'tekfix');
  return FirebaseFirestore.instance
      .collection('shops/$shop/services/_job_photos/photos');
}

final _photoCache = <String, Uint8List>{};

/// The photo's JPEG bytes, or null when it is gone (deleted after 3 months)
/// or cannot be loaded.
Future<Uint8List?> jobPhotoBytes(String id) async {
  final hit = _photoCache[id];
  if (hit != null) return hit;
  try {
    final d = await _photoCol().doc(id).get().timeout(const Duration(seconds: 10));
    final b = d.data()?['jpg'];
    if (b is Blob) return _photoCache[id] = b.bytes;
  } catch (_) {}
  return null;
}

/// Takes a photo (camera on phones, a file on PC), saves it, returns its id.
Future<String?> takeJobPhoto(BuildContext context) async {
  final camera = !kIsWeb && (Platform.isAndroid || Platform.isIOS);
  final XFile? f;
  try {
    f = await ImagePicker().pickImage(
      source: camera ? ImageSource.camera : ImageSource.gallery,
      maxWidth: 1024,
      maxHeight: 1024,
      imageQuality: 55,
    );
  } catch (e) {
    if (context.mounted) {
      toast(context, 'ക്യാമറ തുറക്കാൻ പറ്റിയില്ല: $e', error: true);
    }
    return null;
  }
  if (f == null) return null;
  try {
    final bytes = await f.readAsBytes();
    if (bytes.length > 900 * 1024) {
      throw 'ഫോട്ടോ വളരെ വലുതാണ്';
    }
    final ref = _photoCol().doc();
    _photoCache[ref.id] = bytes;
    // Not awaited to the server: offline, Firestore queues it and syncs later.
    ref.set({
      'jpg': Blob(bytes),
      'createdAt': DateTime.now().toIso8601String(),
    }).catchError((_) {});
    return ref.id;
  } catch (e) {
    if (context.mounted) {
      toast(context, 'ഫോട്ടോ സേവ് ആയില്ല: $e', error: true);
    }
    return null;
  }
}

/// Photos are kept this long after the job was created (owner rule).
const kJobPhotoKeepDays = 90;

/// Deletes device photos of jobs older than [kJobPhotoKeepDays] from the
/// cloud and clears them from the job. Runs at most once a day; returns the
/// number of photos removed. [deleter] is injectable for tests.
Future<int> purgeOldJobPhotos(
    {DateTime? now, Future<void> Function(String id)? deleter}) async {
  final at = now ?? DateTime.now();
  final today = '${at.year}-${at.month}-${at.day}';
  if (Db.setting('job_photo_purge_day', '') == today) return 0;
  final del = deleter ??
      (id) async {
        _photoCache.remove(id);
        await _photoCol().doc(id).delete().timeout(const Duration(seconds: 20));
      };
  var removed = 0;
  for (final k in Db.services.keys.toList()) {
    final raw = Db.services.get(k);
    if (raw is! Map) continue;
    final photos = jobPhotos(raw);
    final created = DateTime.tryParse('${raw['createdAt'] ?? ''}');
    if (photos.isEmpty ||
        created == null ||
        at.difference(created).inDays < kJobPhotoKeepDays) {
      continue;
    }
    final left = <String>[];
    for (final p in photos) {
      try {
        await del(p);
        removed++;
      } catch (_) {
        left.add(p); // offline etc.: try again another day
      }
    }
    await Db.services.put(k, {
      ...Map<String, dynamic>.from(raw),
      'photos': left,
      'updatedAt': at.toIso8601String(),
    });
  }
  await Db.settings.put('job_photo_purge_day', today);
  return removed;
}

/// Thumbnails + "add photo" button. [onChanged] gets the new URL list.
class JobPhotosField extends StatefulWidget {
  final List<String> photos;
  final ValueChanged<List<String>> onChanged;
  final String title;
  final String subtitle;
  final int max;
  const JobPhotosField(
      {super.key,
      required this.photos,
      required this.onChanged,
      this.title = 'ഉപകരണത്തിന്റെ ഫോട്ടോ (കേടുപാടുകളുടെ തെളിവ്)',
      this.subtitle = '3 മാസം കഴിഞ്ഞാൽ ഫോട്ടോ തനിയെ ഡിലീറ്റ് ആകും',
      this.max = kMaxJobPhotos});

  @override
  State<JobPhotosField> createState() => _JobPhotosFieldState();
}

class _JobPhotosFieldState extends State<JobPhotosField> {
  bool _busy = false;

  Future<void> _add() async {
    setState(() => _busy = true);
    final url = await takeJobPhoto(context);
    if (!mounted) return;
    setState(() => _busy = false);
    if (url != null) widget.onChanged([...widget.photos, url]);
  }

  void _open(String url) => showDialog(
        context: context,
        builder: (c) => Dialog(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Flexible(
                child: InteractiveViewer(child: _JobPhoto(url, size: null))),
            Row(mainAxisAlignment: MainAxisAlignment.end, children: [
              TextButton.icon(
                onPressed: () {
                  Navigator.pop(c);
                  // shortcut: the Firestore doc stays (staff cannot delete); tiny orphan, clean up if it grows.
                  widget.onChanged([...widget.photos]..remove(url));
                },
                icon: const Icon(Icons.delete_outline_rounded),
                label: const Text('നീക്കുക'),
              ),
              TextButton(
                  onPressed: () => Navigator.pop(c),
                  child: const Text('Close')),
            ]),
          ]),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(widget.title,
          style: TextStyle(fontWeight: FontWeight.w700, color: muted)),
      if (widget.subtitle.isNotEmpty)
        Text(widget.subtitle, style: TextStyle(fontSize: 11.5, color: muted)),
      const SizedBox(height: 6),
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final p in widget.photos)
          InkWell(
            onTap: () => _open(p),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: _JobPhoto(p, size: 72),
            ),
          ),
        if (widget.photos.length < widget.max)
          SizedBox(
            width: 72,
            height: 72,
            child: OutlinedButton(
              style: OutlinedButton.styleFrom(padding: EdgeInsets.zero),
              onPressed: _busy ? null : _add,
              child: _busy
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.add_a_photo_rounded),
            ),
          ),
      ]),
    ]);
  }
}

/// One saved photo (loads from Firestore, cached).
class _JobPhoto extends StatelessWidget {
  final String id;
  final double? size;
  const _JobPhoto(this.id, {required this.size});

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    Widget empty(IconData i) => Container(
        width: size ?? 200,
        height: size ?? 200,
        color: muted.withValues(alpha: 0.15),
        child: Icon(i));
    return FutureBuilder<Uint8List?>(
      future: jobPhotoBytes(id),
      builder: (_, s) => s.connectionState != ConnectionState.done
          ? empty(Icons.hourglass_empty_rounded)
          : s.data == null
              ? empty(Icons.image_not_supported_outlined)
              : Image.memory(s.data!,
                  width: size, height: size, fit: size == null ? BoxFit.contain : BoxFit.cover),
    );
  }
}

const kScreenConditions = ['Good', 'Cracked', 'Scratched'];
const kBodyConditions = ['Good', 'Dented', 'Scratched'];
const kPowerStates = ['ON', 'OFF'];
const kYesNo = ['Yes', 'No'];
const kDeadRiskConsentText =
    'വാട്ടർ ഡാമേജ് / ഡെഡ് / പൊട്ടിയ ഫോൺ: സർവീസിനിടെ ഫോൺ പൂർണ്ണമായും ഡെഡ് ആകാൻ സാധ്യതയുണ്ടെന്ന് കസ്റ്റമർ സമ്മതിച്ചു (Risk agreed)';

/// Screen / body / power at intake, picked with chips (printed on the
/// job sheet). [value] keys: screenCondition, bodyCondition, power.
class JobConditionPicker extends StatelessWidget {
  final Map<String, String> value;
  final ValueChanged<Map<String, String>> onChanged;
  const JobConditionPicker(
      {super.key, required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    Widget line(String label, String key, List<String> opts) => Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Row(children: [
            SizedBox(
                width: 56, child: Text(label, style: TextStyle(color: muted))),
            Expanded(
              child: Wrap(spacing: 6, runSpacing: 4, children: [
                for (final o in opts)
                  ChoiceChip(
                    label: Text(o),
                    visualDensity: VisualDensity.compact,
                    selected: value[key] == o,
                    onSelected: (on) =>
                        onChanged({...value, key: on ? o : ''}),
                  ),
              ]),
            ),
          ]),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('ഉപകരണത്തിന്റെ അവസ്ഥ (Condition)',
          style: TextStyle(fontWeight: FontWeight.w700, color: muted)),
      const SizedBox(height: 4),
      line('Screen', 'screenCondition', kScreenConditions),
      line('Body', 'bodyCondition', kBodyConditions),
      line('Power', 'power', kPowerStates),
      line('SIM card', 'simCard', kYesNo),
      line('Memory', 'memoryCard', kYesNo),
    ]);
  }
}

Map<String, String> jobConditionOf(Map? job) => {
      for (final k in [
        'screenCondition',
        'bodyCondition',
        'power',
        'simCard',
        'memoryCard'
      ])
        k: '${job?[k] ?? ''}',
    };

/// The consent tick box.
class DataLossConsentTile extends StatelessWidget {
  final bool value;
  final ValueChanged<bool> onChanged;
  final String text;
  const DataLossConsentTile(
      {super.key,
      required this.value,
      required this.onChanged,
      this.text = kDataLossConsentText});

  @override
  Widget build(BuildContext context) => CheckboxListTile(
        contentPadding: EdgeInsets.zero,
        controlAffinity: ListTileControlAffinity.leading,
        value: value,
        onChanged: (v) => onChanged(v ?? false),
        title: Text(text, style: const TextStyle(fontSize: 13)),
      );
}
