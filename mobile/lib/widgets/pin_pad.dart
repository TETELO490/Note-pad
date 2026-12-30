import 'package:flutter/material.dart';

class PinPad extends StatelessWidget {
  final String value;
  final int length;
  final ValueChanged<String> onChanged;
  final ValueChanged<String>? onComplete;
  final String? error;
  final String? label;

  const PinPad({
    super.key,
    required this.value,
    required this.length,
    required this.onChanged,
    this.onComplete,
    this.error,
    this.label,
  });

  void _onDigit(String digit) {
    if (value.length >= length) return;
    final next = value + digit;
    onChanged(next);
    if (next.length == length && onComplete != null) {
      onComplete!(next);
    }
  }

  void _onBackspace() {
    if (value.isEmpty) return;
    onChanged(value.substring(0, value.length - 1));
  }

  @override
  Widget build(BuildContext context) {
    const keys = ['1', '2', '3', '4', '5', '6', '7', '8', '9', '', '0', 'back'];

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (label != null) ...[
          Text(
            label!,
            style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 13),
          ),
          const SizedBox(height: 16),
        ],
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: List.generate(length, (idx) {
            final filled = idx < value.length;
            final hasError = error != null && error!.isNotEmpty;
            return Container(
              width: 40,
              height: 48,
              margin: const EdgeInsets.symmetric(horizontal: 5),
              decoration: BoxDecoration(
                color: hasError
                    ? const Color(0x33EF4444)
                    : filled
                        ? const Color(0xFF1B212D)
                        : const Color(0xFF13171F),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: hasError
                      ? const Color(0xFFEF4444)
                      : filled
                          ? const Color(0xFF3B82F6)
                          : const Color(0xFF2A3140),
                ),
              ),
              alignment: Alignment.center,
              child: AnimatedScale(
                scale: filled ? 1.0 : 0.0,
                duration: const Duration(milliseconds: 120),
                child: Container(
                  width: 10,
                  height: 10,
                  decoration: const BoxDecoration(
                    color: Color(0xFFF1F5F9),
                    shape: BoxShape.circle,
                  ),
                ),
              ),
            );
          }),
        ),
        const SizedBox(height: 10),
        SizedBox(
          height: 20,
          child: error != null
              ? Text(
                  error!,
                  style: const TextStyle(
                    color: Color(0xFFF87171),
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                  ),
                )
              : null,
        ),
        const SizedBox(height: 10),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 276),
          child: GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: keys.length,
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 3,
              crossAxisSpacing: 10,
              mainAxisSpacing: 10,
              childAspectRatio: 1.4,
            ),
            itemBuilder: (context, idx) {
              final k = keys[idx];
              if (k.isEmpty) return const SizedBox.shrink();
              if (k == 'back') {
                return Material(
                  color: Colors.transparent,
                  borderRadius: BorderRadius.circular(12),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: value.isEmpty ? null : _onBackspace,
                    child: Center(
                      child: Icon(
                        Icons.backspace_outlined,
                        color: value.isEmpty
                            ? const Color(0xFF475569)
                            : const Color(0xFFCBD5E1),
                        size: 22,
                      ),
                    ),
                  ),
                );
              }
              return Material(
                color: const Color(0xFF161920),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                  side: const BorderSide(color: Color(0xFF262B36)),
                ),
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => _onDigit(k),
                  child: Center(
                    child: Text(
                      k,
                      style: const TextStyle(
                        color: Color(0xFFF1F5F9),
                        fontSize: 22,
                        fontWeight: FontWeight.w500,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}
