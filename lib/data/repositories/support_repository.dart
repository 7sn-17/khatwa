import 'package:khatwa/data/models/support_ticket.dart';
import 'package:khatwa/data/supabase/supabase_service.dart';

/// Support, one-way (Stage D).
///
/// A member opens a ticket; the platform admin replies; the member reads it
/// here and continues on WhatsApp/Telegram. **There is no member reply call on
/// purpose** — support is not a chat, so this repository can only create a
/// ticket, list the caller's tickets, read one, and mark its replies read.
///
/// Reads are bounded and on-demand: the list on tab open, one ticket on card
/// open. No Realtime, no polling.
class SupportRepository {
  /// How many tickets one tab load reads.
  static const listLimit = 30;

  /// The caller's own tickets, newest activity first.
  Future<List<SupportTicketSummary>> fetchTickets({
    int limit = listLimit,
  }) async {
    final data = await SupabaseService.client.rpc<Object?>(
      'my_support_tickets',
      params: <String, Object?>{'p_limit': limit},
    );
    if (data is! List<dynamic>) return const <SupportTicketSummary>[];
    return <SupportTicketSummary>[
      for (final row in data)
        SupportTicketSummary.fromJson(row as Map<String, Object?>),
    ];
  }

  /// The badge: how many support replies the caller has not read.
  Future<int> fetchUnreadCount() async {
    final data = await SupabaseService.client.rpc<Object?>(
      'my_unread_support_count',
    );
    return data is num ? data.toInt() : 0;
  }

  /// One ticket with its replies, as a single document.
  Future<SupportTicketDetail> fetchTicket(String ticketId) async {
    final data = await SupabaseService.client.rpc<Object?>(
      'support_ticket',
      params: <String, Object?>{'p_ticket': ticketId},
    );
    return SupportTicketDetail.fromJson(data! as Map<String, Object?>);
  }

  /// Marks that ticket's unread replies read; returns how many were marked.
  Future<int> markRead(String ticketId) async {
    final data = await SupabaseService.client.rpc<Object?>(
      'mark_support_read',
      params: <String, Object?>{'p_ticket': ticketId},
    );
    return data is num ? data.toInt() : 0;
  }

  /// Opens a ticket. The subject and body are required by the server; a group
  /// id is only accepted from that group's admin.
  Future<void> createTicket({
    String? groupId,
    required String subject,
    required String body,
  }) async {
    await SupabaseService.client.rpc<Object?>(
      'create_support_ticket',
      params: <String, Object?>{
        'p_group': groupId,
        'p_subject': subject,
        'p_body': body,
      },
    );
  }
}
