import 'package:breast_milk/data/database/inventory_clock.dart';
import 'package:breast_milk/data/database/database_providers.dart';
import 'package:breast_milk/features/intake/application/intake_service.dart';
import 'package:breast_milk/domain/models/milk_enums.dart';
import 'package:breast_milk/domain/models/milk_record.dart';
import 'package:breast_milk/domain/models/milk_status_event.dart';
import 'package:breast_milk/domain/repositories/milk_repository.dart';
import 'package:breast_milk/shared/widgets/app_empty_state.dart';
import 'package:breast_milk/shared/widgets/checkout_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

final inventoryRecordsProvider = inventoryDataProvider;

final inventoryPendingPrintsProvider =
    FutureProvider.autoDispose<List<MilkRecord>>((ref) {
      ref.watch(inventoryRecordsProvider);
      return ref.watch(milkRepositoryProvider).pendingPrints();
    });

class InventoryPage extends ConsumerStatefulWidget {
  const InventoryPage({super.key});
  static const routeName = 'inventory';

  @override
  ConsumerState<InventoryPage> createState() => _InventoryPageState();
}

class _InventoryPageState extends ConsumerState<InventoryPage> {
  MilkStatus? _statusFilter;
  String _search = '';
  bool _pendingPrintsOnly = false;

  @override
  Widget build(BuildContext context) {
    final nowUtc = ref.watch(inventoryClockProvider);
    final records = ref.watch(
      _pendingPrintsOnly
          ? inventoryPendingPrintsProvider
          : inventoryRecordsProvider,
    );
    return Scaffold(
      appBar: AppBar(title: const Text('库存')),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
              child: TextField(
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search_rounded),
                  hintText: '搜索编号或备注',
                ),
                onChanged: (value) => setState(() => _search = value),
              ),
            ),
            SizedBox(
              height: 52,
              child: ListView(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
                scrollDirection: Axis.horizontal,
                children: [
                  _statusChip(null, '全部'),
                  FilterChip(
                    label: const Text('待打印'),
                    selected: _pendingPrintsOnly,
                    onSelected: (value) =>
                        setState(() => _pendingPrintsOnly = value),
                  ),
                  for (final status in [
                    MilkStatus.frozenInStock,
                    MilkStatus.refrigeratedInStock,
                    MilkStatus.thawing,
                    MilkStatus.expired,
                  ])
                    _statusChip(status, _statusLabel(status)),
                ],
              ),
            ),
            Expanded(
              child: records.when(
                loading: () => const Center(child: Text('正在读取库存')),
                error: (_, _) => const AppEmptyState(
                  icon: Icons.kitchen_outlined,
                  title: '还没有库存记录',
                  message: '库存暂时不可用，请稍后重试。',
                ),
                data: (items) {
                  final visible = items.where((item) {
                    final effective = item.effectiveStatusAt(nowUtc);
                    final statusOk =
                        _statusFilter == null || effective == _statusFilter;
                    final query = _search.trim();
                    return statusOk &&
                        (query.isEmpty ||
                            item.id.contains(query) ||
                            item.foodNotes.contains(query));
                  }).toList();
                  visible.sort((a, b) {
                    final rank = _statusRank(a.effectiveStatusAt(nowUtc))
                        .compareTo(_statusRank(b.effectiveStatusAt(nowUtc)));
                    if (rank != 0) return rank;
                    if (a.status == MilkStatus.frozenInStock &&
                        b.status == MilkStatus.frozenInStock) {
                      return b.storedAtUtc.compareTo(a.storedAtUtc);
                    }
                    return a.storedAtUtc.compareTo(b.storedAtUtc);
                  });
                  if (visible.isEmpty) {
                    if (_statusFilter != null ||
                        _pendingPrintsOnly ||
                        _search.trim().isNotEmpty) {
                      return const Center(
                        child: AppEmptyState(
                          icon: Icons.filter_alt_off_outlined,
                          title: '没有符合筛选条件的记录',
                          message: '调整筛选条件或清空搜索后再试。',
                        ),
                      );
                    }
                    return const Center(
                      child: AppEmptyState(
                        icon: Icons.kitchen_outlined,
                        title: '还没有库存记录',
                        message: '入库后的母乳会按最早使用时间排列在这里。',
                      ),
                    );
                  }
                  return RefreshIndicator(
                    onRefresh: () async =>
                        ref.invalidate(inventoryRecordsProvider),
                    child: ListView.separated(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                      itemCount: visible.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                      itemBuilder: (context, index) => _RecordTile(
                        record: visible[index],
                        effectiveStatus: visible[index].effectiveStatusAt(
                          nowUtc,
                        ),
                        onTap: () => _showDetails(visible[index]),
                        onDiscard: () => _discardRecord(visible[index]),
                        onDelete: () => _deleteRecord(visible[index]),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  FilterChip _statusChip(MilkStatus? status, String label) => FilterChip(
    label: Text(label),
    selected: _statusFilter == status,
    onSelected: (_) => setState(() => _statusFilter = status),
  );

  int _statusRank(MilkStatus status) =>
      status == MilkStatus.frozenInStock ? 0 : 1;

  String _statusLabel(MilkStatus status) => switch (status) {
    MilkStatus.frozenInStock => '冷冻在库',
    MilkStatus.refrigeratedInStock => '冷藏在库',
    MilkStatus.thawing => '解冻中',
    MilkStatus.expired => '已过期',
    _ => status.name,
  };

  Future<void> _showDetails(MilkRecord record) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) => _RecordDetails(
        record: record,
        statusLabel: _statusLabel,
        events: ref.read(milkRepositoryProvider).eventsFor(record.id),
        onReprint: () async {
          Navigator.pop(context);
          await _reprintRecord(record);
        },
        onAction: (action) async {
          int? amount;
          if (action == MilkAction.partialCheckOut) {
            amount = await showCheckoutDialog(
              context,
              record,
              allowPartial: true,
            );
            if (amount == null || !mounted || !sheetContext.mounted) return;
            if (amount == record.amountMl) {
              action = MilkAction.checkOut;
              amount = null;
            }
          }
          Navigator.pop(context);
          try {
            await ref
                .read(milkRepositoryProvider)
                .transition(
                  TransitionMilkRecordCommand(
                    id: record.id,
                    action: action,
                    amountMl: amount,
                    expectedAmountMl: record.amountMl,
                    occurredAtUtc: DateTime.now().toUtc(),
                  ),
                );
            ref.invalidate(inventoryRecordsProvider);
          } catch (_) {
            if (mounted) {
              ScaffoldMessenger.of(context)
                  .showSnackBar(const SnackBar(content: Text('当前状态不允许此操作')));
            }
          }
        },
      ),
    );
  }

  Future<void> _reprintRecord(MilkRecord record) async {
    try {
      final tags = await ref
          .read(milkRepositoryProvider)
          .foodTagsByIds(record.foodTagIds);
      final foodNames = tags.map((tag) => tag.name);
      final result = await ref
          .read(intakeServiceProvider)
          .reprint(record, foodNames: foodNames);
      if (!mounted) return;
      ref.invalidate(inventoryRecordsProvider);
      final message = result.printState == IntakePrintState.printed
          ? '重复打印标签已发送'
          : result.printerFailure?.displayMessage ?? '重复打印失败，请重试';
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('重复打印失败，请重试')));
      }
    }
  }

  Future<bool> _discardRecord(MilkRecord record) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('确认标记丢弃'),
        content: Text('确定将编号 ${record.id} 标记为已丢弃吗？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('标记丢弃'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) {
      return false;
    }
    try {
      await ref
          .read(milkRepositoryProvider)
          .transition(
            TransitionMilkRecordCommand(
              id: record.id,
              action: MilkAction.discard,
              occurredAtUtc: DateTime.now().toUtc(),
            ),
          );
      ref.invalidate(inventoryRecordsProvider);
      return true;
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('标记丢弃失败，请重试')));
      }
      return false;
    }
  }

  Future<bool> _deleteRecord(MilkRecord record) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('确认删除记录'),
        content: Text('确定永久删除编号 ${record.id} 吗？删除后无法恢复。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) {
      return false;
    }
    try {
      await ref.read(milkRepositoryProvider).deleteById(record.id);
      ref.invalidate(inventoryRecordsProvider);
      return true;
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('删除失败，请重试')));
      }
      return false;
    }
  }
}

class _RecordTile extends StatefulWidget {
  const _RecordTile({
    required this.record,
    required this.effectiveStatus,
    required this.onTap,
    required this.onDiscard,
    required this.onDelete,
  });
  final MilkRecord record;
  final MilkStatus effectiveStatus;
  final VoidCallback onTap;
  final Future<bool> Function() onDiscard;
  final Future<bool> Function() onDelete;

  @override
  State<_RecordTile> createState() => _RecordTileState();
}

class _RecordTileState extends State<_RecordTile> {
  static const _actionWidth = 144.0;
  double _revealed = 0;

  void _onHorizontalDragUpdate(DragUpdateDetails details) {
    setState(() {
      _revealed = (_revealed - details.delta.dx).clamp(0, _actionWidth);
    });
  }

  void _onHorizontalDragEnd(DragEndDetails details) {
    setState(() {
      _revealed = _revealed > _actionWidth / 2 ? _actionWidth : 0;
    });
  }

  @override
  Widget build(BuildContext context) {
    final status = switch (widget.effectiveStatus) {
      MilkStatus.frozenInStock => '冷冻在库',
      MilkStatus.refrigeratedInStock => '冷藏在库',
      MilkStatus.thawing => '解冻中',
      MilkStatus.expired => '已过期',
      MilkStatus.checkedOut => '已出库',
      MilkStatus.discarded => '已丢弃',
    };
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: Stack(
        alignment: Alignment.centerRight,
        children: [
          Positioned(
            top: 0,
            bottom: 0,
            right: 0,
            width: _actionWidth,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: _actionWidth / 2,
                  height: double.infinity,
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: Colors.orange.shade700,
                      shape: const RoundedRectangleBorder(),
                      padding: EdgeInsets.zero,
                    ),
                    onPressed: _revealed == 0
                        ? null
                        : () async {
                            if (await widget.onDiscard()) {
                              setState(() => _revealed = 0);
                            }
                          },
                    child: const Icon(Icons.archive_outlined),
                  ),
                ),
                SizedBox(
                  width: _actionWidth / 2,
                  height: double.infinity,
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: Theme.of(context).colorScheme.error,
                      shape: const RoundedRectangleBorder(),
                      padding: EdgeInsets.zero,
                    ),
                    onPressed: _revealed == 0
                        ? null
                        : () async {
                            if (await widget.onDelete()) {
                              setState(() => _revealed = 0);
                            }
                          },
                    child: const Icon(Icons.delete_outline),
                  ),
                ),
              ],
            ),
          ),
          AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOut,
            transform: Matrix4.translationValues(-_revealed, 0, 0),
            child: GestureDetector(
              onHorizontalDragUpdate: _onHorizontalDragUpdate,
              onHorizontalDragEnd: _onHorizontalDragEnd,
              onTap: () {
                if (_revealed > 0) {
                  setState(() => _revealed = 0);
                } else {
                  widget.onTap();
                }
              },
              child: Card(
                margin: EdgeInsets.zero,
                child: ListTile(
                  leading: const Icon(Icons.water_drop_outlined),
                  title: Text('${widget.record.amountMl} mL · $status'),
                  subtitle: Text(
                    '${widget.record.id}\n到期 ${DateFormat('M月d日 HH:mm').format(widget.record.expiresAtUtc.toLocal())}'
                    '${_printStatusLabel(widget.record.printStatus)}',
                  ),
                  isThreeLine: true,
                  trailing: const Icon(Icons.chevron_right_rounded),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _RecordDetails extends ConsumerWidget {
  const _RecordDetails({
    required this.record,
    required this.statusLabel,
    required this.events,
    required this.onAction,
    required this.onReprint,
  });
  final MilkRecord record;
  final String Function(MilkStatus) statusLabel;
  final Future<List<MilkStatusEvent>> events;
  final Future<void> Function(MilkAction) onAction;
  final Future<void> Function() onReprint;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final effectiveStatus = record.effectiveStatusAt(
      ref.watch(inventoryClockProvider),
    );
    final actions = <Widget>[];
    actions.add(
      OutlinedButton.icon(
        onPressed: onReprint,
        icon: const Icon(Icons.print_outlined),
        label: const Text('重复打印条码'),
      ),
    );
    if (effectiveStatus == MilkStatus.frozenInStock) {
      actions.add(
        FilledButton.icon(
          onPressed: () => onAction(MilkAction.startThawing),
          icon: const Icon(Icons.ac_unit),
          label: const Text('开始解冻'),
        ),
      );
    }
    if (effectiveStatus == MilkStatus.frozenInStock ||
        effectiveStatus == MilkStatus.thawing) {
      actions.add(
        OutlinedButton.icon(
          onPressed: () => onAction(MilkAction.refrigerate),
          icon: const Icon(Icons.kitchen_outlined),
          label: const Text('转冷藏'),
        ),
      );
    }
    if (effectiveStatus == MilkStatus.refrigeratedInStock &&
        record.amountMl > 1) {
      actions.add(
        OutlinedButton.icon(
          onPressed: () => onAction(MilkAction.partialCheckOut),
          icon: const Icon(Icons.water_drop_outlined),
          label: const Text('部分出库'),
        ),
      );
    }
    if (effectiveStatus.isActive) {
      actions.add(
        FilledButton.icon(
          onPressed: () => onAction(MilkAction.checkOut),
          icon: const Icon(Icons.output_rounded),
          label: Text(
            effectiveStatus == MilkStatus.refrigeratedInStock ? '全部出库' : '整袋出库',
          ),
        ),
      );
    }
    if (effectiveStatus == MilkStatus.checkedOut) {
      actions.add(
        OutlinedButton.icon(
          onPressed: () => onAction(MilkAction.undoCheckOut),
          icon: const Icon(Icons.undo_rounded),
          label: const Text('撤销出库'),
        ),
      );
    }
    if (effectiveStatus == MilkStatus.expired) {
      actions.add(
        FilledButton.icon(
          onPressed: () => onAction(MilkAction.discard),
          icon: const Icon(Icons.delete_outline),
          label: const Text('标记丢弃'),
        ),
      );
    }
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('库存详情', style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 12),
              Text(record.id, style: Theme.of(context).textTheme.titleMedium),
              Text('${record.amountMl} mL · ${statusLabel(effectiveStatus)}'),
              if (record.printStatus != PrintStatus.printed)
                Text(_printStatusLabel(record.printStatus)),
              Text(
                '入库：${DateFormat('yyyy年M月d日 HH:mm').format(record.storedAtUtc.toLocal())}',
              ),
              Text(
                '最终期限：${DateFormat('yyyy年M月d日 HH:mm').format(record.expiresAtUtc.toLocal())}',
              ),
              if (record.foodNotes.isNotEmpty) Text('备注：${record.foodNotes}'),
              const SizedBox(height: 16),
              FutureBuilder<List<MilkStatusEvent>>(
                future: events,
                builder: (context, snapshot) => ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  initiallyExpanded: true,
                  title: const Text('状态时间线'),
                  children: [
                    if (snapshot.hasError)
                      const ListTile(title: Text('时间线暂不可用'))
                    else if (snapshot.data case final history?
                        when history.isNotEmpty)
                      ...history.map(
                        (event) => ListTile(
                          dense: true,
                          leading: const Icon(Icons.circle, size: 10),
                          title: Text(
                            event.type ==
                                    MilkStatusEventType.partiallyCheckedOut
                                ? '部分出库 ${event.metadata["amountMl"]} mL'
                                : _eventLabel(event.type),
                          ),
                          subtitle: Text(
                            DateFormat('yyyy年M月d日 HH:mm')
                                .format(event.occurredAtUtc.toLocal()),
                          ),
                        ),
                      )
                    else
                      const ListTile(title: Text('暂无状态事件')),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              ...actions.map(
                (action) => Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: action,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

String _eventLabel(MilkStatusEventType type) => switch (type) {
  MilkStatusEventType.partiallyCheckedOut => '部分出库',
  MilkStatusEventType.refrigerated => '转冷藏',
  MilkStatusEventType.created => '创建记录',
  MilkStatusEventType.thawingStarted => '开始解冻',
  MilkStatusEventType.checkedOut => '整袋出库',
  MilkStatusEventType.checkOutUndone => '撤销出库',
  MilkStatusEventType.expired => '标记过期',
  MilkStatusEventType.discarded => '标记丢弃',
};

String _printStatusLabel(PrintStatus status) => switch (status) {
  PrintStatus.notPrinted => '\n标签：未打印',
  PrintStatus.printing => '\n标签：打印中（可稍后重试）',
  PrintStatus.printed => '',
  PrintStatus.failed => '\n标签：打印失败，请重试',
  PrintStatus.needsUpdate => '\n标签：内容已更新，请重打',
};
