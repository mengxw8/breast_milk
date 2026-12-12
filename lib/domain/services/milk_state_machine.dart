import 'package:breast_milk/domain/models/milk_enums.dart';

class MilkStateMachine {
  const MilkStateMachine();

  MilkTransition transition({
    required MilkStatus currentStatus,
    required MilkAction action,
    required DateTime atUtc,
    required DateTime expiresAtUtc,
    MilkStatus? restoreStatus,
  }) {
    if (!atUtc.isUtc || !expiresAtUtc.isUtc) {
      throw const MilkTransitionFailure('utc_required');
    }

    final isActive = currentStatus.isActive;
    final hasExpired = !atUtc.isBefore(expiresAtUtc);
    if (hasExpired && action == MilkAction.undoCheckOut) {
      throw const MilkTransitionFailure('milk_expired');
    }
    if (hasExpired &&
        isActive &&
        action != MilkAction.markExpired &&
        action != MilkAction.discard) {
      throw const MilkTransitionFailure('milk_expired');
    }

    final target = switch ((currentStatus, action)) {
      (
        MilkStatus.frozenInStock || MilkStatus.thawing,
        MilkAction.refrigerate,
      ) =>
        MilkStatus.refrigeratedInStock,
      (MilkStatus.refrigeratedInStock, MilkAction.partialCheckOut) =>
        MilkStatus.refrigeratedInStock,
      (MilkStatus.frozenInStock, MilkAction.startThawing) => MilkStatus.thawing,
      (
        MilkStatus.frozenInStock ||
            MilkStatus.refrigeratedInStock ||
            MilkStatus.thawing,
        MilkAction.checkOut,
      ) =>
        MilkStatus.checkedOut,
      (
        MilkStatus.frozenInStock ||
            MilkStatus.refrigeratedInStock ||
            MilkStatus.thawing,
        MilkAction.markExpired,
      )
          when hasExpired =>
        MilkStatus.expired,
      (MilkStatus.frozenInStock, MilkAction.discard) => MilkStatus.discarded,
      (MilkStatus.refrigeratedInStock, MilkAction.discard) =>
        MilkStatus.discarded,
      (MilkStatus.thawing, MilkAction.discard) => MilkStatus.discarded,
      (MilkStatus.expired, MilkAction.discard) => MilkStatus.discarded,
      (MilkStatus.checkedOut, MilkAction.discard) => MilkStatus.discarded,
      (MilkStatus.checkedOut, MilkAction.undoCheckOut)
          when restoreStatus?.isActive == true =>
        restoreStatus!,
      _ => throw const MilkTransitionFailure('transition_not_allowed'),
    };

    return MilkTransition(
      from: currentStatus,
      to: target,
      action: action,
      eventType: _eventType(action),
      occurredAtUtc: atUtc,
    );
  }

  MilkStatusEventType _eventType(MilkAction action) => switch (action) {
    MilkAction.refrigerate => MilkStatusEventType.refrigerated,
    MilkAction.partialCheckOut => MilkStatusEventType.partiallyCheckedOut,
    MilkAction.startThawing => MilkStatusEventType.thawingStarted,
    MilkAction.checkOut => MilkStatusEventType.checkedOut,
    MilkAction.markExpired => MilkStatusEventType.expired,
    MilkAction.discard => MilkStatusEventType.discarded,
    MilkAction.undoCheckOut => MilkStatusEventType.checkOutUndone,
  };
}

class MilkTransition {
  const MilkTransition({
    required this.from,
    required this.to,
    required this.action,
    required this.eventType,
    required this.occurredAtUtc,
  });

  final MilkStatus from;
  final MilkStatus to;
  final MilkAction action;
  final MilkStatusEventType eventType;
  final DateTime occurredAtUtc;
}

class MilkTransitionFailure implements Exception {
  const MilkTransitionFailure(this.code);

  final String code;

  @override
  String toString() => 'MilkTransitionFailure($code)';
}
