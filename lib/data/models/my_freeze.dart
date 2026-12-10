/// The caller's freeze, as `my_freeze` reports it (PRD §7).
///
/// Freezes are bought with points (70, one per month, one stored) and used on a
/// day the member has not finished yet — they protect the personal and the
/// group streak. The server decides every one of those conditions, so this is
/// only what the chip and the accordion need to render honestly: the real
/// balance, the real price, and whether buy/use are actually available now.
class MyFreeze {
  /// Creates the counter.
  const MyFreeze({
    required this.balance,
    required this.price,
    required this.activeFreezes,
    required this.usedThisMonth,
    required this.canBuy,
  });

  /// Decodes the single `my_freeze` row.
  factory MyFreeze.fromJson(Map<String, Object?> json) => MyFreeze(
    balance: (json['balance'] as num?)?.toInt() ?? 0,
    price: (json['price'] as num?)?.toInt() ?? 70,
    activeFreezes: (json['active_freezes'] as num?)?.toInt() ?? 0,
    usedThisMonth: (json['used_this_month'] as bool?) ?? false,
    canBuy: (json['can_buy'] as bool?) ?? false,
  );

  /// The caller's lifetime points balance — what a freeze is bought with.
  final int balance;

  /// The price of one freeze (70).
  final int price;

  /// How many unused freezes are stored.
  final int activeFreezes;

  /// Whether one was already bought this month.
  final bool usedThisMonth;

  /// Whether the server would accept a purchase right now (balance ≥ price and
  /// none bought this month).
  final bool canBuy;

  /// Whether there is a stored freeze to use. Whether it may be used *today in
  /// this group* is the server's call at use time (the wird must still be
  /// unfinished).
  bool get canUse => activeFreezes > 0;
}
