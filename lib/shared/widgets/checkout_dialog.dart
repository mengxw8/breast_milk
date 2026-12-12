import 'package:breast_milk/domain/models/milk_enums.dart';
import 'package:breast_milk/domain/models/milk_record.dart';
import 'package:flutter/material.dart';

typedef CheckoutChoice = ({MilkAction action, int? amountMl});

Future<CheckoutChoice?> showCheckoutDialog(
  BuildContext context,
  MilkRecord record,
) {
  final allowPartial =
      record.status == MilkStatus.refrigeratedInStock && record.amountMl > 1;
  final canRefrigerate =
      record.status == MilkStatus.frozenInStock ||
      record.status == MilkStatus.thawing;
  const CheckoutChoice full = (action: MilkAction.checkOut, amountMl: null);
  const CheckoutChoice refrigerate = (
    action: MilkAction.refrigerate,
    amountMl: null,
  );
  int? amount = allowPartial ? null : record.amountMl;
  return showDialog<CheckoutChoice>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, refresh) {
        final value = amount;
        final valid = value != null && value > 0 && value <= record.amountMl;
        return AlertDialog(
          scrollable: true,
          title: Text(canRefrigerate ? '转冷藏或整袋出库' : '冷藏奶出库'),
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
            if (canRefrigerate)
              OutlinedButton(
                onPressed: () => Navigator.pop(context, refrigerate),
                child: const Text('转冷藏'),
              ),
            if (allowPartial)
              TextButton(
                onPressed: () => Navigator.pop(context, full),
                child: const Text('全部出库'),
              ),
            FilledButton(
              onPressed: valid
                  ? () => Navigator.pop<CheckoutChoice>(
                      context,
                      value == record.amountMl
                          ? full
                          : (
                              action: MilkAction.partialCheckOut,
                              amountMl: value,
                            ),
                    )
                  : null,
              child: Text(canRefrigerate ? '整袋出库' : '确认出库'),
            ),
          ],
        );
      },
    ),
  );
}
