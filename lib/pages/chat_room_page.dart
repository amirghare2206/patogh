import 'package:flutter/material.dart';
import 'package:patogh/services/media_service.dart';
import 'package:patogh/state/app_state.dart';
import 'package:patogh/widgets/media_attachment_strip.dart';
import 'package:patogh/widgets/media_picker_panel.dart';

class ChatRoomPage extends StatefulWidget {
  final String roomId;
  final String title;
  final bool canPost;
  const ChatRoomPage({
    super.key,
    required this.roomId,
    required this.title,
    this.canPost = true,
  });

  @override
  State<ChatRoomPage> createState() => _ChatRoomPageState();
}

class _ChatRoomPageState extends State<ChatRoomPage> {
  final controller = TextEditingController();
  final media = <SelectedMedia>[];
  bool showPicker = false;
  bool _loading = true;
  bool _sending = false;
  String? _loadError;

  @override
  void initState() {
    super.initState();
    _openRoom();
  }

  Future<void> _openRoom() async {
    try {
      await appState.startChatRoom(widget.roomId);
      if (mounted) setState(() { _loading = false; _loadError = null; });
    } catch (error) {
      if (mounted) setState(() { _loading = false; _loadError = error.toString(); });
    }
  }

  @override
  void dispose() {
    controller.dispose();
    appState.stopChatRoom();
    super.dispose();
  }

  Future<void> _send() async {
    final text = controller.text.trim();
    if (_sending || (text.isEmpty && media.isEmpty)) return;
    final sendingMedia = List<SelectedMedia>.from(media);
    setState(() => _sending = true);
    try {
      await appState.sendMessage(widget.roomId, text, media: sendingMedia);
      if (!mounted) return;
      controller.clear();
      setState(() {
        media.clear();
        showPicker = false;
      });
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('ارسال پیام انجام نشد: $error')),
        );
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _messageActions(BuildContext context, dynamic message) async {
    if (message.mine) {
      final action = await showModalBottomSheet<String>(
        context: context,
        builder: (sheetContext) => SafeArea(
          child: Wrap(children: [
            ListTile(leading: const Icon(Icons.edit_rounded), title: const Text('ویرایش پیام'), onTap: () => Navigator.pop(sheetContext, 'edit')),
            ListTile(leading: const Icon(Icons.delete_outline_rounded), title: const Text('حذف پیام'), onTap: () => Navigator.pop(sheetContext, 'delete')),
          ]),
        ),
      );
      if (!mounted || action == null) return;
      if (action == 'delete') {
        try {
          await appState.deleteChatMessage(widget.roomId, message.id);
        } catch (error) {
          if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('حذف پیام انجام نشد: $error')));
        }
      } else if (action == 'edit') {
        final editController = TextEditingController(text: message.text);
        final edited = await showDialog<String>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: const Text('ویرایش پیام'),
            content: TextField(controller: editController, maxLength: 4000, minLines: 1, maxLines: 5),
            actions: [
              TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('انصراف')),
              FilledButton(onPressed: () => Navigator.pop(dialogContext, editController.text.trim()), child: const Text('ذخیره')),
            ],
          ),
        );
        editController.dispose();
        if (edited == null || edited.isEmpty) return;
        try {
          await appState.editChatMessage(widget.roomId, message.id, edited);
        } catch (error) {
          if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('ویرایش پیام انجام نشد: $error')));
        }
      }
      return;
    }
    try {
      await appState.reportContent(targetType: 'chat_message', targetId: message.id);
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('گزارش ثبت شد.')));
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('ثبت گزارش انجام نشد: $error')));
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(widget.title),
      leading: IconButton(
        onPressed: () => Navigator.of(context).pop(),
        icon: const Icon(Icons.arrow_forward_rounded),
      ),
    ),
    body: AnimatedBuilder(
      animation: appState,
      builder: (context, _) {
        final messages = appState.roomMessages(widget.roomId);
        return Column(
          children: [
            if (_loading) const LinearProgressIndicator(minHeight: 2),
            if (_loadError != null)
              Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  children: [
                    Text('دسترسی به این اتاق یا دریافت پیام‌ها ممکن نشد: $_loadError', textAlign: TextAlign.center, style: const TextStyle(color: const Color(0xFFEEDCA6))),
                    TextButton(onPressed: _openRoom, child: const Text('تلاش دوباره')),
                  ],
                ),
              ),
            Expanded(
              child: _loading && messages.isEmpty
                  ? const Center(child: CircularProgressIndicator())
                  : messages.isEmpty
                      ? const Center(child: Text('هنوز پیامی در این گفت‌وگو ثبت نشده است.', style: TextStyle(color: Color(0xFFC2C9D9))))
                      : ListView.builder(
                          padding: const EdgeInsets.all(18),
                          itemCount: messages.length,
                          itemBuilder: (context, index) {
                            final msg = messages[index];
                            return GestureDetector(
                              onLongPress: msg.id.isEmpty || msg.isDeleted
                                  ? null
                                  : () => _messageActions(context, msg),
                              child: Align(
                                alignment: msg.mine ? Alignment.centerLeft : Alignment.centerRight,
                                child: Container(
                                  margin: const EdgeInsets.only(bottom: 10),
                                  padding: const EdgeInsets.all(12),
                                  constraints: const BoxConstraints(maxWidth: 320),
                                  decoration: BoxDecoration(
                                    color: msg.mine ? const Color(0xFF5A3B1D) : const Color(0xFF1E1E1E),
                                    borderRadius: BorderRadius.circular(16),
                                  ),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.end,
                                    children: [
                                      if (msg.isDeleted)
                                        const Text('این پیام حذف شده است.', style: TextStyle(color: Colors.white54, fontStyle: FontStyle.italic))
                                      else if (msg.text.isNotEmpty)
                                        Text(msg.text),
                                      if (msg.media.isNotEmpty) ...[
                                        const SizedBox(height: 8),
                                        MediaAttachmentStrip(media: msg.media, height: 110),
                                      ],
                                      const SizedBox(height: 4),
                                      Text(
                                        '${msg.time}${msg.editedAt == null ? '' : ' • ویرایش‌شده'}',
                                        style: const TextStyle(fontSize: 10, color: Color(0xFFC2C9D9)),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
            ),
            if (!widget.canPost)
              const Padding(
                padding: EdgeInsets.all(12),
                child: Text('این کانال فقط برای مدیران و مالک قابل ارسال است؛ پیام‌ها برای اعضا قابل مشاهده‌اند.', textAlign: TextAlign.center, style: TextStyle(color: Color(0xFFC2C9D9), fontSize: 11)),
              ),
            if (showPicker && widget.canPost)
              Container(
                padding: const EdgeInsets.fromLTRB(10, 8, 10, 4),
                color: const Color(0xFF111111),
                child: MediaPickerPanel(items: media, postOrStory: false, allowAudio: true),
              ),
            Container(
              padding: const EdgeInsets.all(10),
              color: const Color(0xFF141414),
              child: Row(
                children: [
                  IconButton(
                    onPressed: !widget.canPost || _sending || _loadError != null ? null : () => setState(() => showPicker = !showPicker),
                    icon: const Icon(Icons.attach_file_rounded),
                  ),
                  Expanded(
                    child: TextField(
                      controller: controller,
                      enabled: widget.canPost && !_sending && _loadError == null,
                      decoration: const InputDecoration(hintText: 'پیام...'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filled(
                    onPressed: !widget.canPost || _sending || _loadError != null ? null : _send,
                    icon: _sending
                        ? const SizedBox(width: 17, height: 17, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.send_rounded),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    ),
  );
}
