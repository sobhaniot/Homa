import 'package:flutter/material.dart';

/// قاب مشترک همهٔ کارت‌ها؛ تغییر پوسته نباید به نوع ماژول وابسته باشد.
class HomaGlassCard extends StatelessWidget {
  const HomaGlassCard({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(18),
    decoration: BoxDecoration(
      color: const Color(0xCC1D303D),
      borderRadius: BorderRadius.circular(22),
      border: Border.all(color: const Color(0x55658091)),
      boxShadow: const [
        BoxShadow(
          color: Color(0x28000000),
          blurRadius: 22,
          offset: Offset(0, 10),
        ),
      ],
    ),
    child: Material(type: MaterialType.transparency, child: child),
  );
}
