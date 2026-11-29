import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../models/player.dart';
import '../../providers/game_state_provider.dart';

class TeamChatDrawer extends StatefulWidget {
  const TeamChatDrawer({super.key});

  @override
  State<TeamChatDrawer> createState() => _TeamChatDrawerState();
}

class _TeamChatDrawerState extends State<TeamChatDrawer> {
  final _textController = TextEditingController();
  final _scrollController = ScrollController();

  List<String> _getQuickCallouts(PlayerRole role) {
    if (role == PlayerRole.hunter) {
      return [
        "🎯 Shadow Spotted Nearby!",
        "🔄 Flanking from Left",
        "📍 Pincer from Center",
        "👻 Cloak Activated - Pushing!",
        "⏳ Hold Position & Wait",
      ];
    } else {
      return [
        "🚨 I'm Downed! Need Revive!",
        "👁️ Hunter Spotted Nearby!",
        "🏃 Heading into Safe Zone",
        "🧪 Found an Energy Drink!",
        "🤝 Regroup on My Position!",
      ];
    }
  }

  @override
  void dispose() {
    _textController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<GameStateProvider>();
    final me = state.me;

    if (me == null) return const SizedBox.shrink();

    final isHunter = me.isHunter;
    final isSpectator = me.isSpectator;
    final teamColor = isHunter
        ? Colors.redAccent
        : (isSpectator ? Colors.amberAccent : Colors.cyanAccent);
    final teamTitle = isHunter
        ? "HUNTER CO-OP TACTICAL CHAT"
        : (isSpectator ? "OBSERVER CHAT" : "SHADOW TEAM RADIO");

    final quickCallouts = _getQuickCallouts(me.role);

    return Container(
      height: MediaQuery.of(context).size.height * 0.65,
      decoration: const BoxDecoration(
        color: Color(0xFF111827),
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        border: Border(top: BorderSide(color: Colors.white24, width: 1.5)),
        boxShadow: [BoxShadow(color: Colors.black87, blurRadius: 20)],
      ),
      child: Column(
        children: [
          // Drag Handle
          Center(
            child: Container(
              margin: const EdgeInsets.only(top: 10, bottom: 6),
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.white24,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),

          // Header
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    Icon(
                      isHunter ? Icons.track_changes : (isSpectator ? Icons.remove_red_eye : Icons.shield),
                      color: teamColor,
                      size: 20,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      teamTitle,
                      style: TextStyle(
                        color: teamColor,
                        fontWeight: FontWeight.w900,
                        fontSize: 13,
                        letterSpacing: 1.2,
                      ),
                    ),
                  ],
                ),
                IconButton(
                  icon: const Icon(Icons.close, color: Colors.white54, size: 20),
                  onPressed: () {
                    state.setChatSheetClosed();
                    Navigator.of(context).pop();
                  },
                ),
              ],
            ),
          ),
          const Divider(color: Colors.white12, height: 1),

          // Quick Callout Chips (Essential for running outdoors!)
          Container(
            height: 44,
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: ListView.separated(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              scrollDirection: Axis.horizontal,
              itemCount: quickCallouts.length,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (context, index) {
                final callout = quickCallouts[index];
                return ActionChip(
                  backgroundColor: teamColor.withOpacity(0.12),
                  side: BorderSide(color: teamColor.withOpacity(0.4)),
                  label: Text(
                    callout,
                    style: TextStyle(color: Colors.white.withOpacity(0.9), fontSize: 11, fontWeight: FontWeight.bold),
                  ),
                  onPressed: () {
                    state.sendTeamChat(callout);
                    _scrollToBottom();
                  },
                );
              },
            ),
          ),
          const Divider(color: Colors.white10, height: 1),

          // Message Stream List
          Expanded(
            child: state.teamMessages.isEmpty
                ? Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.chat_bubble_outline, color: Colors.white24, size: 40),
                        const SizedBox(height: 8),
                        Text(
                          "No team radio chatter yet.\nTap a quick callout above or type below!",
                          style: TextStyle(color: Colors.white38, fontSize: 12),
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                  )
                : ListView.builder(
                    controller: _scrollController,
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    itemCount: state.teamMessages.length,
                    itemBuilder: (context, index) {
                      final msg = state.teamMessages[index];
                      final isMine = msg.senderId == me.id;

                      return Align(
                        alignment: isMine ? Alignment.centerRight : Alignment.centerLeft,
                        child: Container(
                          margin: const EdgeInsets.symmetric(vertical: 4),
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                          constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.75),
                          decoration: BoxDecoration(
                            color: isMine ? teamColor.withOpacity(0.25) : const Color(0xFF1E293B),
                            borderRadius: BorderRadius.only(
                              topLeft: const Radius.circular(12),
                              topRight: const Radius.circular(12),
                              bottomLeft: isMine ? const Radius.circular(12) : Radius.zero,
                              bottomRight: isMine ? Radius.zero : const Radius.circular(12),
                            ),
                            border: Border.all(
                              color: isMine ? teamColor.withOpacity(0.6) : Colors.white12,
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: isMine ? CrossAxisAlignment.end : CrossAxisAlignment.start,
                            children: [
                              if (!isMine)
                                Text(
                                  msg.senderName,
                                  style: TextStyle(
                                    color: teamColor,
                                    fontSize: 10,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              Text(
                                msg.text,
                                style: const TextStyle(color: Colors.white, fontSize: 13, height: 1.3),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),

          // Input Bar
          SafeArea(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: const BoxDecoration(
                color: Color(0xFF161E2E),
                border: Border(top: BorderSide(color: Colors.white10)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _textController,
                      style: const TextStyle(color: Colors.white, fontSize: 13),
                      decoration: InputDecoration(
                        hintText: "Type tactical radio message...",
                        hintStyle: const TextStyle(color: Colors.white38, fontSize: 12),
                        filled: true,
                        fillColor: Colors.black38,
                        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(20),
                          borderSide: BorderSide.none,
                        ),
                      ),
                      onSubmitted: (val) {
                        if (val.trim().isNotEmpty) {
                          state.sendTeamChat(val);
                          _textController.clear();
                          _scrollToBottom();
                        }
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton(
                    style: IconButton.styleFrom(
                      backgroundColor: teamColor,
                      foregroundColor: Colors.black,
                    ),
                    icon: const Icon(Icons.send_rounded, size: 18),
                    onPressed: () {
                      final text = _textController.text;
                      if (text.trim().isNotEmpty) {
                        state.sendTeamChat(text);
                        _textController.clear();
                        _scrollToBottom();
                      }
                    },
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
