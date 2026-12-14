import 'package:flutter/material.dart';

import '../../config/theme.dart';
import '../run_features/rf_common.dart';

// Comentarios de una sesión del plan entre el coach y el atleta (Sprint 7).
// La misma hoja sirve a los dos lados: el coach desde el detalle del atleta
// (POST /clubs/:id/groups/:gid/athletes/:uid/comments) y el atleta desde su
// plan (GET/POST /plan/comments).

/// Burbuja de un comentario: los míos a la derecha.
class CommentBubble extends StatelessWidget {
  final Map comment;
  const CommentBubble({super.key, required this.comment});

  @override
  Widget build(BuildContext context) {
    final mine = comment['mine'] == true;
    final coach = comment['fromCoach'] == true;
    final author = (comment['author'] as Map?)?['name']?.toString() ?? (coach ? 'Coach' : 'Atleta');
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 420),
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
        decoration: BoxDecoration(
          color: mine ? AppTheme.primary.withValues(alpha: 0.16) : AppTheme.surfaceAlt,
          borderRadius: BorderRadius.circular(AppTheme.radiusSmall),
          border: Border(left: BorderSide(color: coach ? AppTheme.primary : AppTheme.tertiary, width: 3)),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(
            '${coach ? '🧢 ' : ''}$author · ${timeAgo(comment['createdAt'])}',
            style: AppTheme.bodySmall.copyWith(color: AppTheme.grey, fontSize: 11),
          ),
          const SizedBox(height: 2),
          Text(comment['text'].toString(), style: AppTheme.bodyMedium),
        ]),
      ),
    );
  }
}

/// Hoja con la conversación de un día y un campo para escribir. `initial`
/// trae los comentarios ya existentes; `send` publica uno y devuelve el
/// comentario creado. Devuelve true si se envió algo.
Future<bool> showSessionComments(
  BuildContext context, {
  required String title,
  String? subtitle,
  required Future<List<Map>> Function() initial,
  required Future<Map> Function(String text) send,
  String hint = 'Escribe un comentario…',
}) async {
  final sent = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppTheme.surface,
    constraints: const BoxConstraints(maxWidth: 640),
    builder: (_) => _CommentsSheet(title: title, subtitle: subtitle, initial: initial, send: send, hint: hint),
  );
  return sent == true;
}

class _CommentsSheet extends StatefulWidget {
  final String title;
  final String? subtitle;
  final Future<List<Map>> Function() initial;
  final Future<Map> Function(String text) send;
  final String hint;
  const _CommentsSheet({required this.title, this.subtitle, required this.initial, required this.send, required this.hint});

  @override
  State<_CommentsSheet> createState() => _CommentsSheetState();
}

class _CommentsSheetState extends State<_CommentsSheet> {
  final _text = TextEditingController();
  List<Map>? _list;
  String? _error;
  bool _busy = false;
  bool _sent = false;

  @override
  void initState() {
    super.initState();
    widget.initial().then((l) {
      if (mounted) setState(() => _list = l);
    }).catchError((Object e) {
      if (mounted) setState(() => _error = rfError(e));
    });
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final t = _text.text.trim();
    if (t.isEmpty || _busy) return;
    setState(() => _busy = true);
    try {
      final c = await widget.send(t);
      _text.clear();
      _sent = true;
      if (mounted) setState(() => _list = [...?_list, c]);
    } catch (e) {
      if (mounted) rfSnack(context, rfError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final list = _list;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.pop(context, _sent);
      },
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(widget.title, style: AppTheme.titleMedium),
              if (widget.subtitle != null) Text(widget.subtitle!, style: AppTheme.bodySmall.copyWith(color: AppTheme.grey)),
              const SizedBox(height: 12),
              ConstrainedBox(
                constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.45),
                child: _error != null
                    ? Text(_error!, style: AppTheme.bodySmall.copyWith(color: AppTheme.error))
                    : list == null
                        ? const Center(child: Padding(padding: EdgeInsets.all(16), child: CircularProgressIndicator()))
                        : list.isEmpty
                            ? Padding(
                                padding: const EdgeInsets.symmetric(vertical: 12),
                                child: Text('Aún no hay comentarios en este día.', style: AppTheme.bodySmall.copyWith(color: AppTheme.grey)),
                              )
                            : ListView(shrinkWrap: true, children: [for (final c in list) CommentBubble(comment: c)]),
              ),
              const SizedBox(height: 8),
              Row(children: [
                Expanded(
                  child: TextField(
                    controller: _text,
                    minLines: 1,
                    maxLines: 4,
                    maxLength: 500,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => _send(),
                    decoration: InputDecoration(hintText: widget.hint, counterText: ''),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filled(
                  tooltip: 'Enviar',
                  onPressed: _busy ? null : _send,
                  icon: _busy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.send),
                ),
              ]),
            ]),
          ),
        ),
      ),
    );
  }
}
