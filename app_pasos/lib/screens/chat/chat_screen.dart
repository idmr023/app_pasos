import 'package:flutter/material.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:provider/provider.dart';
import '../../config/theme.dart';
import '../../providers/chat_provider.dart';
import '../../models/chat_message.dart';
import '../../widgets/coach_avatar.dart';
import '../../widgets/confirm_dialog.dart';
import '../../widgets/loading_states.dart';
import '../../widgets/ui_kit.dart';
import '../coach/marathon_coach_screen.dart';

class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key});

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final _controller = TextEditingController();
  final _scrollController = ScrollController();
  CoachAvatarStyle _avatar = const CoachAvatarStyle();

  @override
  void initState() {
    super.initState();
    CoachAvatarStyle.load().then((s) {
      if (mounted) setState(() => _avatar = s);
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
    });
  }

  void _sendMessage([String? preset]) {
    final text = (preset ?? _controller.text).trim();
    if (text.isEmpty) return;
    if (context.read<ChatProvider>().isLoading) return;
    _controller.clear();
    context.read<ChatProvider>().sendMessage(text).then((_) => _scrollToBottom());
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 16),
            Row(
              children: [
                Tooltip(
                  message: 'Personalizar coach',
                  child: Semantics(
                    button: true,
                    child: GestureDetector(
                      key: const ValueKey('customizeCoach'),
                      onTap: () async {
                        final s = await showCoachAvatarCustomizer(context, _avatar);
                        if (s != null && mounted) setState(() => _avatar = s);
                      },
                      child: Stack(
                        children: [
                          Consumer<ChatProvider>(
                            builder: (_, chat, __) => CoachAvatar(
                              size: 56,
                              style: _avatar,
                              mood: chat.isLoading ? CoachMood.curious : CoachMood.happy,
                            ),
                          ),
                          // Lápiz: se ve que el avatar se puede cambiar.
                          Positioned(
                            right: 0,
                            bottom: 0,
                            child: Container(
                              padding: const EdgeInsets.all(3),
                              decoration: BoxDecoration(
                                color: AppTheme.surfaceAlt,
                                shape: BoxShape.circle,
                                border: Border.all(color: AppTheme.borderStrong),
                              ),
                              child: const Icon(Icons.edit, size: 12, color: AppTheme.white),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(_avatar.name == 'Coach' ? 'Coach' : _avatar.name, style: AppTheme.headlineLarge, maxLines: 1, overflow: TextOverflow.ellipsis),
                      const SizedBox(height: 4),
                      Consumer<ChatProvider>(
                        builder: (_, chat, __) => Text(
                          chat.offlineMode
                              ? 'Sin IA · base de conocimiento y tus datos'
                              : 'IA + base de conocimiento',
                          style: AppTheme.bodySmall.copyWith(color: AppTheme.grey),
                        ),
                      ),
                    ],
                  ),
                ),
                Consumer<ChatProvider>(
                  builder: (_, chat, __) => Tooltip(
                    message: 'Modo sin IA: respuestas instantáneas con la base de conocimiento',
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('Sin IA', style: AppTheme.bodySmall),
                        Switch(
                          key: const ValueKey('coachOfflineSwitch'),
                          value: chat.offlineMode,
                          onChanged: (v) => chat.setOfflineMode(v),
                        ),
                      ],
                    ),
                  ),
                ),
                Consumer<ChatProvider>(
                  builder: (_, chat, __) {
                    if (chat.messages.isEmpty) return const SizedBox.shrink();
                    return IconButton(
                      tooltip: 'Borrar conversación',
                      visualDensity: VisualDensity.compact,
                      onPressed: () => _showClearDialog(context),
                      icon: const Icon(Icons.delete_outline, color: AppTheme.darkGrey, size: 20),
                    );
                  },
                ),
              ],
            ),
            const SizedBox(height: 14),
            // El coach de maratón (perfil, check-in del domingo y bitácora)
            // vive aquí, junto al chat que usa esos mismos datos.
            Container(
              decoration: AppTheme.panel(),
              clipBehavior: Clip.antiAlias,
              child: Material(
                color: Colors.transparent,
                child: NavRow(
                  key: const ValueKey('coachMarathonEntry'),
                  icon: Icons.event_available_outlined,
                  title: 'Coach de maratón',
                  subtitle: 'Perfil de corredor, check-in del domingo y bitácora',
                  onTap: () => pushScreen(context, const MarathonCoachScreen()),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Expanded(
              child: Consumer<ChatProvider>(
                builder: (_, chat, __) {
                  if (!chat.initialized) {
                    return const AppLoading();
                  }

                  if (chat.messages.isEmpty) {
                    return _buildEmptyState();
                  }

                  final isNearBottom = _scrollController.hasClients &&
                      _scrollController.position.maxScrollExtent - _scrollController.position.pixels < 200;
                  if (isNearBottom || chat.isLoading) {
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (_scrollController.hasClients) {
                        _scrollController.animateTo(
                          _scrollController.position.maxScrollExtent,
                          duration: const Duration(milliseconds: 100),
                          curve: Curves.easeOut,
                        );
                      }
                    });
                  }

                  return ListView.builder(
                    controller: _scrollController,
                    padding: const EdgeInsets.only(bottom: 8),
                    itemCount: chat.messages.length + (chat.isLoading ? 1 : 0),
                    itemBuilder: (_, i) {
                      if (i == chat.messages.length) {
                        return _buildTypingIndicator();
                      }
                      return _buildMessageBubble(chat.messages[i]);
                    },
                  );
                },
              ),
            ),
            const SizedBox(height: 4),
            Consumer<ChatProvider>(
              builder: (_, chat, __) {
                if (chat.error != null) {
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(chat.error!, style: AppTheme.bodySmall.copyWith(color: AppTheme.error)),
                  );
                }
                if (chat.notice != null) {
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text('ℹ️ ${chat.notice!}', style: AppTheme.bodySmall.copyWith(color: AppTheme.gold)),
                  );
                }
                return const SizedBox.shrink();
              },
            ),
            _buildSuggestions(),
            _buildInputBar(),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyState() {
    return ListView(
      children: [
        _buildBotMessage('¡Hola! Soy tu Coach. Te ayudo con rutinas, carreras, nutrición y con la app. Respondo con IA y, si no está disponible (o activas "Sin IA"), con mi base de conocimiento.'),
        const SizedBox(height: 12),
        _buildBotMessage('Pruébame con:\n• 📊 "¿Cuántos pasos llevo hoy?" · "Mi mejor carrera"\n• 🧮 "¿A qué ritmo hago 10 km en 55 min?" · "¿Cuánto haría en 21K?"\n• 💧 "¿Cuánta agua tomo si peso 60 kg?" · "Mi IMC"\n• 📚 "¿Qué como antes de correr?" · "Me duele la rodilla"'),
      ],
    );
  }

  /// Preguntas sugeridas (según la última respuesta). Tocar = enviar.
  Widget _buildSuggestions() {
    return Consumer<ChatProvider>(
      builder: (_, chat, __) {
        if (chat.isLoading || chat.suggestions.isEmpty) return const SizedBox.shrink();
        return SizedBox(
          height: 40,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.only(bottom: 6),
            itemCount: chat.suggestions.length,
            separatorBuilder: (_, __) => const SizedBox(width: 6),
            itemBuilder: (_, i) => ActionChip(
              label: Text(chat.suggestions[i], style: AppTheme.bodySmall.copyWith(color: AppTheme.white)),
              backgroundColor: AppTheme.surface,
              side: BorderSide(color: AppTheme.primary.withValues(alpha: 0.35)),
              onPressed: () => _sendMessage(chat.suggestions[i]),
            ),
          ),
        );
      },
    );
  }

  /// Etiqueta de origen: 🤖 IA o 📚 base de conocimiento + fuentes usadas.
  Widget _buildOrigin(ChatMessage msg) {
    if (msg.mode == null) return const SizedBox.shrink();
    if (msg.fromCompanion) {
      return Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Text('🏠 Desde Inicio · diario del coach', style: AppTheme.bodySmall.copyWith(fontSize: 12, color: AppTheme.secondary)),
      );
    }
    final kb = msg.fromKnowledgeBase;
    final label = kb ? '📚 Base de conocimiento' : '🤖 IA';
    final sources = msg.sources.map((s) => s.title).join(' · ');
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Text(
        sources.isEmpty ? label : '$label · Fuente: $sources',
        style: AppTheme.bodySmall.copyWith(
          fontSize: 12,
          color: kb ? AppTheme.gold : AppTheme.primary,
        ),
      ),
    );
  }

  Widget _buildBotMessage(String text) {
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.8),
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: AppTheme.surface.withValues(alpha: 0.6),
          borderRadius: BorderRadius.circular(4),
          border: Border.all(color: Colors.white.withValues(alpha: 0.06)),
        ),
        child: Text(text, style: AppTheme.bodyLarge),
      ),
    );
  }

  Widget _buildMessageBubble(ChatMessage msg) {
    final isUser = msg.isUser;
    final time = '${msg.timestamp.hour.toString().padLeft(2, '0')}:${msg.timestamp.minute.toString().padLeft(2, '0')}';

    return Align(
      alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.8),
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          color: isUser
              ? AppTheme.primary.withValues(alpha: 0.2)
              : AppTheme.surface.withValues(alpha: 0.6),
          borderRadius: BorderRadius.circular(4).copyWith(
            bottomRight: isUser ? const Radius.circular(4) : null,
            bottomLeft: !isUser ? const Radius.circular(4) : null,
          ),
          border: Border.all(
            color: isUser
                ? AppTheme.primary.withValues(alpha: 0.3)
                : Colors.white.withValues(alpha: 0.06),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            MarkdownBody(
              data: msg.content,
              selectable: true,
              styleSheet: MarkdownStyleSheet(
                p: AppTheme.bodyLarge.copyWith(
                  color: isUser ? AppTheme.white : AppTheme.grey,
                ),
                strong: AppTheme.bodyLarge.copyWith(
                  fontWeight: FontWeight.w700,
                  color: isUser ? AppTheme.white : AppTheme.grey,
                ),
                em: AppTheme.bodyLarge.copyWith(
                  fontStyle: FontStyle.italic,
                  color: isUser ? AppTheme.white : AppTheme.grey,
                ),
                code: AppTheme.bodySmall.copyWith(
                  color: AppTheme.primary,
                  fontFamily: 'monospace',
                ),
                blockquoteDecoration: BoxDecoration(
                  border: Border(left: BorderSide(color: AppTheme.primary, width: 3)),
                  color: AppTheme.primary.withValues(alpha: 0.08),
                ),
                listBullet: AppTheme.bodyLarge.copyWith(
                  color: isUser ? AppTheme.white : AppTheme.grey,
                ),
                h1: AppTheme.titleLarge,
                h2: AppTheme.titleMedium,
                h3: AppTheme.titleMedium.copyWith(fontSize: 14),
              ),
            ),
            if (!isUser) _buildOrigin(msg),
            const SizedBox(height: 4),
            Text(
              time,
              style: AppTheme.bodySmall.copyWith(fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTypingIndicator() {
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        decoration: BoxDecoration(
          color: AppTheme.surface.withValues(alpha: 0.6),
          borderRadius: BorderRadius.circular(4).copyWith(
            bottomLeft: const Radius.circular(4),
          ),
          border: Border.all(color: Colors.white.withValues(alpha: 0.06)),
        ),
        child: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _TypingDot(delay: 0),
            SizedBox(width: 6),
            _TypingDot(delay: 300),
            SizedBox(width: 6),
            _TypingDot(delay: 600),
          ],
        ),
      ),
    );
  }

  Widget _buildInputBar() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
      decoration: BoxDecoration(
        color: AppTheme.surface.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: Colors.white.withValues(alpha: 0.06)),
      ),
      child: Row(
        children: [
          const SizedBox(width: 12),
          Expanded(
            child: TextField(
              controller: _controller,
              textInputAction: TextInputAction.send,
              onSubmitted: (_) => _sendMessage(),
              style: AppTheme.bodyLarge,
              decoration: InputDecoration(
                hintText: 'Escribe un mensaje...',
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                contentPadding: const EdgeInsets.symmetric(vertical: 12),
              ),
            ),
          ),
          Consumer<ChatProvider>(
            builder: (_, chat, __) {
              return GestureDetector(
                onTap: chat.isLoading ? null : () => _sendMessage(),
                child: Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: chat.isLoading
                        ? AppTheme.darkGrey.withValues(alpha: 0.3)
                        : AppTheme.primary,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.send_rounded,
                    color: chat.isLoading ? AppTheme.darkGrey : AppTheme.white,
                    size: 18,
                  ),
                ),
              );
            },
          ),
          const SizedBox(width: 4),
        ],
      ),
    );
  }

  void _showClearDialog(BuildContext context) {
    ConfirmDialog.show(
      context,
      title: '¿Borrar conversación?',
      message: 'Se eliminará todo el historial del chat.',
      confirmLabel: 'Borrar',
      destructive: true,
    ).then((confirmed) {
      if (confirmed && context.mounted) {
        context.read<ChatProvider>().clearConversation();
      }
    });
  }
}

class _TypingDot extends StatefulWidget {
  final int delay;
  const _TypingDot({required this.delay});

  @override
  State<_TypingDot> createState() => _TypingDotState();
}

class _TypingDotState extends State<_TypingDot> with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _animation;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    );
    _animation = Tween<double>(begin: 0.3, end: 1.0).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeInOut),
    );
    Future.delayed(Duration(milliseconds: widget.delay), () {
      if (mounted) _controller.repeat(reverse: true);
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _animation,
      builder: (_, __) {
        return Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(
            color: AppTheme.primary.withValues(alpha: _animation.value),
            shape: BoxShape.circle,
          ),
        );
      },
    );
  }
}
