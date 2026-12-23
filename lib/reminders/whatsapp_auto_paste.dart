// Windows: presses Ctrl+V in the WhatsApp app so the PDF on the clipboard is
// attached without the shop doing it. Never presses Send: the shop checks the
// chat and sends.
import 'dart:ffi';

import 'package:ffi/ffi.dart';
import 'package:win32/win32.dart';

/// True for the WhatsApp desktop app's exe (WhatsApp.exe / WhatsApp.Root.exe).
bool isWhatsAppExe(String path) =>
    path.split(r'\').last.toLowerCase().startsWith('whatsapp');

String _foregroundExe() {
  final pid = calloc<DWORD>();
  final len = calloc<DWORD>()..value = 1024;
  final buf = wsalloc(1024);
  try {
    GetWindowThreadProcessId(GetForegroundWindow(), pid);
    final h = OpenProcess(
        PROCESS_QUERY_LIMITED_INFORMATION,
        FALSE,
        pid.value);
    if (h == 0) return '';
    final ok = QueryFullProcessImageName(h, 0, buf, len);
    CloseHandle(h);
    return ok == 0 ? '' : buf.toDartString();
  } finally {
    free(pid);
    free(len);
    free(buf);
  }
}

bool _pressCtrlV() {
  final inputs = calloc<INPUT>(4);
  try {
    const keys = [
      (VK_CONTROL, false),
      (VK_V, false),
      (VK_V, true),
      (VK_CONTROL, true),
    ];
    for (var i = 0; i < keys.length; i++) {
      inputs[i].type = INPUT_KEYBOARD;
      inputs[i].ki.wVk = keys[i].$1;
      if (keys[i].$2) inputs[i].ki.dwFlags = KEYEVENTF_KEYUP;
    }
    return SendInput(4, inputs, sizeOf<INPUT>()) == 4;
  } finally {
    free(inputs);
  }
}

/// Waits for WhatsApp to come to the front, gives it [settle] to switch to
/// the customer's chat (too short = the file lands in the previous chat),
/// then pastes. False when WhatsApp is not in front: nothing is pressed.
Future<bool> pasteIntoWhatsApp(
    {Duration settle = const Duration(seconds: 4)}) async {
  for (var i = 0; i < 40; i++) {
    if (isWhatsAppExe(_foregroundExe())) {
      await Future<void>.delayed(settle);
      return isWhatsAppExe(_foregroundExe()) && _pressCtrlV();
    }
    await Future<void>.delayed(const Duration(milliseconds: 250));
  }
  return false;
}
