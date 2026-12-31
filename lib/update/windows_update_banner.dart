import 'package:tekfix_erp_pos/theme/tek_tokens.dart';
import 'package:flutter/material.dart';
import 'windows_update_service.dart';
import 'windows_update_dialog.dart';

/// Top notification banner displayed on Dashboard when a new version is available.
class WindowsUpdateBanner extends StatelessWidget {
  const WindowsUpdateBanner({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: WindowsUpdateService.instance,
      builder: (context, _) {
        final service = WindowsUpdateService.instance;
        if (!service.isUpdateAvailable || service.latestRelease == null) {
          return const SizedBox.shrink();
        }

        final release = service.latestRelease!;
        final theme = Theme.of(context);
        final isDark = theme.brightness == Brightness.dark;

        return Container(
          margin: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            color: Theme.of(context).cardColor,
            borderRadius: BorderRadius.circular(4),
            border: Border.all(
              color: const Color(0xFFF0883A).withAlpha(100),
              width: 1.2,
            ),
          ),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: const Color(0xFFF0883A).withAlpha(40),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.system_update_alt,
                  color: Color(0xFFF0883A),
                  size: 22,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        const Text(
                          'പുതിയ അപ്ഡേറ്റ് ലഭ്യമാണ്',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: const Color(0xFF3E9B5F).withAlpha(40),
                            borderRadius: BorderRadius.circular(4),
                            border: Border.all(
                                color: const Color(0xFF3E9B5F).withAlpha(120)),
                          ),
                          child: Text(
                            release.tagName,
                            style: const TextStyle(
                              color: Color(0xFF3E9B5F),
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'നിലവിലെ പതിപ്പ്: v${service.currentVersion} • പുതിയ മാറ്റങ്ങൾ: ${release.body.split('\n').first.replaceAll('#', '').trim()}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: isDark
                            ? const Color(0xFFD6D6D8)
                            : const Color(0xFF58585A),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              TextButton(
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  foregroundColor: isDark ? Colors.white70 : Colors.black87,
                ),
                onPressed: () => service.postponeUpdate(),
                child: const Text('പിന്നീട്'),
              ),
              const SizedBox(width: 8),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFFF0883A),
                  foregroundColor: TekColors.onPrimary,
                  visualDensity: VisualDensity.compact,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
                onPressed: () {
                  WindowsUpdateDialog.show(
                    context,
                    release: release,
                    currentVersion: service.currentVersion,
                  );
                },
                icon: const Icon(Icons.download_rounded, size: 16),
                label: const Text(
                  'ഉടൻ അപ്ഡേറ്റ് ചെയ്യുക',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
