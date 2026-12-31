import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Evaluates a simple sum like `1200+350*2-10%`. Supports + - × ÷ * /,
/// brackets, decimals and a trailing % (x% = x/100). Returns null if invalid.
double? evalCalc(String input) {
  final s = input
      .replaceAll(' ', '')
      .replaceAll(',', '')
      .replaceAll('×', '*')
      .replaceAll('÷', '/');
  if (s.isEmpty) return null;
  var i = 0;
  double? expr() {
    double? factor() {
      if (i >= s.length) return null;
      if (s[i] == '-' || s[i] == '+') {
        final neg = s[i++] == '-';
        final f = factor();
        return f == null ? null : (neg ? -f : f);
      }
      double? v;
      if (s[i] == '(') {
        i++;
        v = expr();
        if (v == null || i >= s.length || s[i] != ')') return null;
        i++;
      } else {
        final start = i;
        while (i < s.length && RegExp(r'[0-9.]').hasMatch(s[i])) {
          i++;
        }
        v = double.tryParse(s.substring(start, i));
        if (v == null) return null;
      }
      while (i < s.length && s[i] == '%') {
        i++;
        v = v! / 100;
      }
      return v;
    }

    double? term() {
      var v = factor();
      while (v != null && i < s.length && (s[i] == '*' || s[i] == '/')) {
        final op = s[i++];
        final r = factor();
        if (r == null || (op == '/' && r == 0)) return null;
        v = op == '*' ? v * r : v / r;
      }
      return v;
    }

    var v = term();
    while (v != null && i < s.length && (s[i] == '+' || s[i] == '-')) {
      final op = s[i++];
      final r = term();
      if (r == null) return null;
      v = op == '+' ? v + r : v - r;
    }
    return v;
  }

  final v = expr();
  return (v == null || i != s.length || !v.isFinite) ? null : v;
}

String fmtCalc(double v) {
  final r = double.parse(v.toStringAsFixed(4));
  return r == r.roundToDouble() ? r.toStringAsFixed(0) : r.toString();
}

/// Quick calculator popup (dashboard). Type with the keyboard or tap keys;
/// Enter / "=" puts the answer in the box to keep calculating.
Future<void> showQuickCalculator(BuildContext context) =>
    showDialog(context: context, builder: (_) => const _QuickCalculator());

class _QuickCalculator extends StatefulWidget {
  const _QuickCalculator();
  @override
  State<_QuickCalculator> createState() => _QuickCalculatorState();
}

class _QuickCalculatorState extends State<_QuickCalculator> {
  final _ctrl = TextEditingController();
  final _focus = FocusNode();

  @override
  void dispose() {
    _ctrl.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _set(String t) => setState(() => _ctrl.value = TextEditingValue(
      text: t, selection: TextSelection.collapsed(offset: t.length)));

  void _key(String k) {
    final t = _ctrl.text;
    switch (k) {
      case 'C':
        _set('');
      case '⌫':
        if (t.isNotEmpty) _set(t.substring(0, t.length - 1));
      case '=':
        final v = evalCalc(t);
        if (v != null) _set(fmtCalc(v));
      default:
        _set(t + k);
    }
    _focus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final result = evalCalc(_ctrl.text);
    const keys = [
      ['C', '(', ')', '÷'],
      ['7', '8', '9', '×'],
      ['4', '5', '6', '-'],
      ['1', '2', '3', '+'],
      ['%', '0', '.', '⌫'],
    ];
    return AlertDialog(
      title: const Text('Calculator (കാൽക്കുലേറ്റർ)'),
      scrollable: true,
      content: SizedBox(
        width: 320,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              key: const Key('calc-input'),
              controller: _ctrl,
              focusNode: _focus,
              autofocus: true,
              textAlign: TextAlign.right,
              style: const TextStyle(fontSize: 22),
              keyboardType: TextInputType.none, // phone: use the keys below
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'[0-9.+\-*/×÷%() ]'))
              ],
              decoration: const InputDecoration(
                  border: OutlineInputBorder(), hintText: '0'),
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) => _key('='),
            ),
            const SizedBox(height: 6),
            Text(
              result == null ? ' ' : '= ${fmtCalc(result)}',
              key: const Key('calc-result'),
              textAlign: TextAlign.right,
              style: const TextStyle(fontSize: 26, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            for (final row in keys)
              Row(children: [
                for (final k in row)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.all(3),
                      child: FilledButton.tonal(
                        style: FilledButton.styleFrom(
                            padding: const EdgeInsets.symmetric(vertical: 10)),
                        onPressed: () => _key(k),
                        child: Text(k, style: const TextStyle(fontSize: 18)),
                      ),
                    ),
                  ),
              ]),
            Padding(
              padding: const EdgeInsets.all(3),
              child: FilledButton(
                  onPressed: () => _key('='),
                  child: const Text('=', style: TextStyle(fontSize: 20))),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: result == null
              ? null
              : () {
                  Clipboard.setData(ClipboardData(text: fmtCalc(result)));
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                      content: Text('Copied (കോപ്പി ചെയ്തു)'),
                      duration: Duration(seconds: 1)));
                },
          child: const Text('Copy'),
        ),
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close')),
      ],
    );
  }
}
