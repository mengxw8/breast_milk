import 'package:breast_milk/domain/models/milk_record.dart';
import 'package:flutter/material.dart';

Future<int?> showCheckoutDialog(
  BuildContext context,
  MilkRecord record, {
  bool allowPartial = false,
}) {
  int? amount = allowPartial ? null : record.amountMl;
  return showDialog<int>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, refresh) {
        final value = amount;
        final valid = value != null && value > 0 && value <= record.amountMl;
        return AlertDialog(
          scrollable: true,
          title: Text(allowPartial ? '冷藏奶出库' : '确认整袋出库'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('${record.amountMl} mL\n编号：${record.id}'),
              if (allowPartial)
                TextField(
                  autofocus: true,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: '出库量',
                    suffixText: 'mL',
                    helperText: valid
                        ? '出库后剩余 ${record.amountMl - value} mL'
                        : '请输入 1 至 ${record.amountMl} 的整数',
                  ),
                  onChanged: (text) =>
                      refresh(() => amount = int.tryParse(text, radix: 10)),
                ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('取消'),
            ),
            if (allowPartial)
              TextButton(
                onPressed: () => Navigator.pop(context, record.amountMl),
                child: const Text('全部出库'),
              ),
            FilledButton(
              onPressed: valid ? () => Navigator.pop(context, value) : null,
              child: const Text('确认出库'),
            ),
          ],
        );
      },
    ),
  );
}
