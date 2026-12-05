import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../core/motion/wumi_motion.dart';
import '../../../core/theme/app_theme_extension.dart';
import '../care_message_models.dart';
import '../care_message_providers.dart';

/// Reusable Patient <-> Clinic asynchronous care messaging thread card backed
/// by `api_list_care_messages`, `api_send_care_message`, and
/// `api_mark_care_messages_read` (migration `0218`).
///
/// Supports both Patient Home / Portal embedding (`silentOnError: true`) and
/// Clinician Patient Chart embedding (`silentOnError: false`).
class CareMessagesThreadCard extends ConsumerStatefulWidget {
  const CareMessagesThreadCard({
    super.key,
    this.patientId,
    this.facilityId,
    this.facilityName = 'Care team',
    this.viewerIsPatient = true,
    this.limit = 50,
    this.silentOnError = false,
    this.showComposer = true,
    this.margin = EdgeInsetsDirectional.zero,
    this.onSendMessage,
  });

  /// Patient UUID. May be `null` for patient self-read (resolved server-side).
  final String? patientId;

  /// Facility UUID for the conversation thread.
  final String? facilityId;

  /// Human-readable facility label shown in the thread header.
  final String facilityName;

  /// True when rendered for the patient; false when rendered for clinic staff.
  final bool viewerIsPatient;

  /// Maximum messages fetched in the thread (1..200).
  final int limit;

  /// When true (e.g. embedded in `PatientHomeScreen`), collapses quietly on
  /// loading, error, or empty state without disrupting isolated widget tests.
  final bool silentOnError;

  /// Whether to render the inline message composer.
  final bool showComposer;

  /// Outer margin applied only when visible content renders.
  final EdgeInsetsGeometry margin;

  /// Optional override callback for sending a message (useful in tests or
  /// custom screens). When omitted, calls [careMessageRepositoryProvider].
  final Future<void> Function(SendCareMessagePayload payload)? onSendMessage;

  @override
  ConsumerState<CareMessagesThreadCard> createState() =>
      _CareMessagesThreadCardState();
}

class _CareMessagesThreadCardState
    extends ConsumerState<CareMessagesThreadCard> {
  final TextEditingController _bodyController = TextEditingController();
  CareMessageCategory _selectedCategory = CareMessageCategory.general;
  bool _submitting = false;
  String? _composerError;
  bool _markingRead = false;
  String? _readError;

  CareMessagesQuery get _query => (
    patientId: widget.patientId,
    facilityId: widget.facilityId,
    limit: widget.limit,
  );

  @override
  void dispose() {
    _bodyController.dispose();
    super.dispose();
  }

  Future<void> _markReadIfNeeded(List<CareMessage> messages) async {
    if (_markingRead || messages.isEmpty) return;
    final patient = widget.patientId;
    final facility = widget.facilityId;
    if (patient == null || facility == null) return;
    setState(() {
      _markingRead = true;
      _readError = null;
    });
    try {
      await ref
          .read(careMessageRepositoryProvider)
          .markMessagesRead(patientId: patient, facilityId: facility);
      if (mounted) ref.invalidate(careMessagesProvider(_query));
    } catch (_) {
      if (mounted) {
        setState(
          () => _readError = 'Could not update read status. Please try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _markingRead = false);
    }
  }

  Future<void> _handleSend(List<CareMessage> existingMessages) async {
    if (_submitting) return;
    final trimmed = _bodyController.text.trim();
    if (trimmed.length < 2) {
      setState(() {
        _composerError = 'Enter at least 2 characters before sending.';
      });
      return;
    }
    if (trimmed.length > 2000) {
      setState(() {
        _composerError = 'Message must be 2,000 characters or fewer.';
      });
      return;
    }

    final resolvedPatientId =
        widget.patientId ??
        (existingMessages.isNotEmpty ? existingMessages.last.patientId : '');
    final resolvedFacilityId =
        widget.facilityId ??
        (existingMessages.isNotEmpty ? existingMessages.last.facilityId : '');

    if (resolvedPatientId.isEmpty || resolvedFacilityId.isEmpty) {
      setState(() {
        _composerError = 'Select a care facility thread before sending.';
      });
      return;
    }

    setState(() {
      _submitting = true;
      _composerError = null;
    });

    final payload = SendCareMessagePayload(
      patientId: resolvedPatientId,
      facilityId: resolvedFacilityId,
      body: trimmed,
      category: _selectedCategory,
    );

    try {
      if (widget.onSendMessage != null) {
        await widget.onSendMessage!(payload);
      } else {
        await ref
            .read(careMessageRepositoryProvider)
            .sendMessage(
              patientId: payload.patientId,
              facilityId: payload.facilityId,
              body: payload.body,
              category: payload.category,
              replyToId: payload.replyToId,
            );
      }
      if (!mounted) return;
      _bodyController.clear();
      setState(() {
        _submitting = false;
        _selectedCategory = CareMessageCategory.general;
      });
      ref.invalidate(careMessagesProvider(_query));
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _composerError = 'Unable to send message right now. Try again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final asyncMessages = ref.watch(careMessagesProvider(_query));

    return asyncMessages.when(
      loading: () => widget.silentOnError
          ? const SizedBox.shrink()
          : Padding(
              padding: widget.margin,
              child: _CareMessagesSkeleton(title: widget.facilityName),
            ),
      error: (_, __) => widget.silentOnError
          ? const SizedBox.shrink()
          : Padding(
              padding: widget.margin,
              child: _CareMessagesErrorCard(
                onRetry: () => ref.invalidate(careMessagesProvider(_query)),
              ),
            ),
      data: (messages) {
        if (messages.isEmpty && widget.silentOnError) {
          return const SizedBox.shrink();
        }
        if (widget.patientId == null || widget.facilityId == null) {
          // The aggregate RPC can return several facilities. Replies and read
          // receipts must always name the conversation the patient selected.
          final threads = <(String, String), String>{
            for (final message in messages)
              if (message.patientId.isNotEmpty && message.facilityId.isNotEmpty)
                (message.patientId, message.facilityId):
                    message.displayFacilityName,
          };
          return Padding(
            padding: widget.margin,
            child: Card(
              child: Column(
                children: [
                  const ListTile(title: Text('Care messages')),
                  if (threads.isEmpty)
                    const ListTile(title: Text('No conversations yet.')),
                  for (final thread in threads.entries)
                    ExpansionTile(
                      key: ValueKey(thread.key),
                      title: Text(thread.value),
                      children: [
                        CareMessagesThreadCard(
                          patientId: thread.key.$1,
                          facilityId: thread.key.$2,
                          facilityName: thread.value,
                          viewerIsPatient: widget.viewerIsPatient,
                          showComposer: widget.showComposer,
                          limit: widget.limit,
                          onSendMessage: widget.onSendMessage,
                        ),
                      ],
                    ),
                ],
              ),
            ),
          );
        }
        return Padding(
          padding: widget.margin,
          child: WumiAnimatedEntrance(
            child: _buildThreadCard(context, messages),
          ),
        );
      },
    );
  }

  Widget _buildThreadCard(BuildContext context, List<CareMessage> messages) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final wumi = theme.extension<WumiColors>();
    final primary = wumi?.primary ?? scheme.primary;
    final border = wumi?.border ?? scheme.outlineVariant;
    final textSecondary = wumi?.textSecondary ?? scheme.onSurfaceVariant;

    final headerFacility = messages.isNotEmpty
        ? messages.last.displayFacilityName
        : widget.facilityName;
    final unreadCount = messages
        .where((m) => m.isUnreadFor(viewerIsPatient: widget.viewerIsPatient))
        .length;

    return Card(
      margin: EdgeInsetsDirectional.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: border),
      ),
      child: Padding(
        padding: const EdgeInsetsDirectional.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 6,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Symbols.chat, size: 20, color: primary),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        'Care messages',
                        style: theme.textTheme.titleMedium,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      headerFacility,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: textSecondary,
                      ),
                    ),
                    if (unreadCount > 0)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: scheme.primaryContainer,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          '$unreadCount unread',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: scheme.onPrimaryContainer,
                            fontWeight: FontWeight.w600,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (messages.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  'No messages yet. Start a conversation with $headerFacility.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: textSecondary,
                  ),
                ),
              )
            else
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (var i = 0; i < messages.length; i++) ...[
                    if (i > 0) const SizedBox(height: 10),
                    _CareMessageBubble(message: messages[i]),
                  ],
                ],
              ),
            if (_readError != null)
              Semantics(liveRegion: true, child: Text(_readError!)),
            if (unreadCount > 0)
              TextButton(
                onPressed: _markingRead
                    ? null
                    : () => _markReadIfNeeded(messages),
                child: const Text('Mark conversation as read'),
              ),
            if (widget.showComposer) ...[
              const SizedBox(height: 14),
              Divider(height: 1, color: border),
              const SizedBox(height: 12),
              _buildComposer(context, messages),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildComposer(BuildContext context, List<CareMessage> messages) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final wumi = theme.extension<WumiColors>();
    final border = wumi?.border ?? scheme.outlineVariant;
    final textSecondary = wumi?.textSecondary ?? scheme.onSurfaceVariant;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (_composerError != null) ...[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: scheme.errorContainer,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              children: [
                Icon(Symbols.error, size: 16, color: scheme.onErrorContainer),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _composerError!,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onErrorContainer,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
        ],
        InputDecorator(
          decoration: InputDecoration(
            labelText: 'Topic',
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 12,
              vertical: 8,
            ),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: BorderSide(color: border),
            ),
          ),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<CareMessageCategory>(
              isExpanded: true,
              isDense: true,
              value: _selectedCategory,
              items: CareMessageCategory.values
                  .map(
                    (cat) => DropdownMenuItem<CareMessageCategory>(
                      value: cat,
                      child: Text(cat.label),
                    ),
                  )
                  .toList(growable: false),
              onChanged: _submitting
                  ? null
                  : (value) {
                      if (value != null) {
                        setState(() => _selectedCategory = value);
                      }
                    },
            ),
          ),
        ),
        const SizedBox(height: 8),
        TextField(
          key: const Key('care_message_composer_input'),
          controller: _bodyController,
          enabled: !_submitting,
          minLines: 2,
          maxLines: 4,
          maxLength: 2000,
          textInputAction: TextInputAction.newline,
          decoration: InputDecoration(
            hintText: widget.viewerIsPatient
                ? 'Ask your clinic about labs, medications, or follow-up…'
                : 'Write a follow-up note or reply to the patient…',
            isDense: true,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: BorderSide(color: border),
            ),
          ),
          onChanged: (_) {
            if (_composerError != null) {
              setState(() => _composerError = null);
            }
          },
        ),
        const SizedBox(height: 6),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 6,
          children: [
            Text(
              'Non-urgent care messaging',
              style: theme.textTheme.labelSmall?.copyWith(color: textSecondary),
            ),
            FilledButton.icon(
              key: const Key('care_message_send_button'),
              onPressed: _submitting ? null : () => _handleSend(messages),
              icon: _submitting
                  ? SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: scheme.onPrimary,
                      ),
                    )
                  : const Icon(Symbols.send, size: 16),
              label: Text(_submitting ? 'Sending…' : 'Send'),
            ),
          ],
        ),
      ],
    );
  }
}

class _CareMessageBubble extends StatelessWidget {
  const _CareMessageBubble({required this.message});

  final CareMessage message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final wumi = theme.extension<WumiColors>();
    final border = wumi?.border ?? scheme.outlineVariant;

    final isMine = message.isMine;
    final bubbleBg = isMine
        ? scheme.primaryContainer
        : scheme.surfaceContainerHighest;
    final bubbleFg = isMine ? scheme.onPrimaryContainer : scheme.onSurface;
    final metaFg = isMine
        ? scheme.onPrimaryContainer.withValues(alpha: 0.78)
        : (wumi?.textSecondary ?? scheme.onSurfaceVariant);

    return LayoutBuilder(
      builder: (context, constraints) {
        final maxBubbleWidth = (constraints.maxWidth * 0.88).clamp(
          160.0,
          480.0,
        );
        return Align(
          alignment: isMine
              ? AlignmentDirectional.centerEnd
              : AlignmentDirectional.centerStart,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: maxBubbleWidth),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: bubbleBg,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: isMine
                      ? scheme.primary.withValues(alpha: 0.25)
                      : border,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        message.displaySenderName,
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: bubbleFg,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: scheme.surface.withValues(alpha: 0.55),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(color: border),
                        ),
                        child: Text(
                          message.category.label,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: bubbleFg,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    message.body,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: bubbleFg,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 2,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        _formatMessageTime(message.createdAt),
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: metaFg,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      if (isMine)
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              message.isReadByCounterpart
                                  ? Symbols.done_all
                                  : Symbols.done,
                              size: 14,
                              color: metaFg,
                              semanticLabel: message.isReadByCounterpart
                                  ? 'Read'
                                  : 'Sent',
                            ),
                            const SizedBox(width: 2),
                            Text(
                              message.isReadByCounterpart ? 'Read' : 'Sent',
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: metaFg,
                              ),
                            ),
                          ],
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _CareMessagesSkeleton extends StatelessWidget {
  const _CareMessagesSkeleton({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final wumi = theme.extension<WumiColors>();
    final border = wumi?.border ?? scheme.outlineVariant;

    return Card(
      margin: EdgeInsetsDirectional.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: border),
      ),
      child: Padding(
        padding: const EdgeInsetsDirectional.all(16),
        child: Row(
          children: [
            const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                'Loading messages with $title…',
                style: theme.textTheme.bodySmall,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CareMessagesErrorCard extends StatelessWidget {
  const _CareMessagesErrorCard({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final wumi = theme.extension<WumiColors>();
    final border = wumi?.border ?? scheme.outlineVariant;

    return Card(
      margin: EdgeInsetsDirectional.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: border),
      ),
      child: Padding(
        padding: const EdgeInsetsDirectional.all(16),
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 8,
          children: [
            Text(
              'Care messages are unavailable right now.',
              style: theme.textTheme.bodySmall,
            ),
            TextButton.icon(
              onPressed: onRetry,
              icon: const Icon(Symbols.refresh, size: 16),
              label: const Text('Retry'),
            ),
          ],
        ),
      ),
    );
  }
}

String _formatMessageTime(DateTime? dt) {
  if (dt == null) return 'Just now';
  final local = dt.toLocal();
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  final month = months[local.month - 1];
  final hh = local.hour.toString().padLeft(2, '0');
  final mm = local.minute.toString().padLeft(2, '0');
  return '$month ${local.day}, $hh:$mm';
}
