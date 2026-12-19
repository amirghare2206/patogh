import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:patogh/config/app_config.dart';
import 'package:patogh/models/v9_models.dart';
import 'package:patogh/services/media_service.dart';
import 'package:patogh/state/app_state.dart';
import 'package:patogh/state/v9_state.dart';
import 'package:patogh/theme/patogh_theme.dart';

class EventMemoriesPage extends StatefulWidget {
  final String eventId;
  final String eventTitle;

  const EventMemoriesPage({
    super.key,
    required this.eventId,
    required this.eventTitle,
  });

  @override
  State<EventMemoriesPage> createState() => _EventMemoriesPageState();
}

class _EventMemoriesPageState extends State<EventMemoriesPage> {
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    await v9State.loadRemoteData();
    await v9State.loadMemoriesForEvent(widget.eventId);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('خاطرات این رویداد'),
        leading: IconButton(
          onPressed: () => Navigator.of(context).pop(),
          icon: const Icon(Icons.arrow_forward_rounded),
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _addMemory(context),
        icon: const Icon(Icons.add_a_photo_rounded),
        label: const Text('ثبت یادگاری'),
      ),
      body: AnimatedBuilder(
        animation: v9State,
        builder: (context, _) {
          final items = v9State.memoriesForEvent(widget.eventId);
          return ListView(
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 110),
            children: [
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFF4A2C19), Color(0xFF20263B)],
                  ),
                  borderRadius: BorderRadius.circular(24),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Icon(
                      Icons.auto_awesome_rounded,
                      color: PatoghTheme.orange,
                      size: 34,
                    ),
                    const SizedBox(height: 10),
                    Text(
                      widget.eventTitle,
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'عکس، ویدئو، متن، صدا یا یادگاری ثبت کن. برای هر محتوا خودت تعیین می‌کنی چه کسانی ببینند و تا چه مدت در فضای مشترک رویداد بماند.',
                      style: TextStyle(
                        color: Color(0xFFE0E4EE),
                        fontSize: 11,
                        height: 1.7,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              if (v9State.loading && items.isEmpty)
                const Padding(
                  padding: EdgeInsets.only(top: 42),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (items.isEmpty)
                const Padding(
                  padding: EdgeInsets.only(top: 42),
                  child: Center(
                    child: Text(
                      'هنوز خاطره‌ای برای این رویداد ثبت نشده.',
                      style: TextStyle(color: Color(0xFFC2C9D9)),
                    ),
                  ),
                )
              else
                ...items.map(_memoryCard),
            ],
          );
        },
      ),
    );
  }

  Widget _memoryCard(EventMemoryItem item) {
    final isText = item.mediaType == MemoryMediaType.text ||
        item.mediaType == MemoryMediaType.guestbook;
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: const Color(0xFF20263B),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFF2A314A)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              CircleAvatar(
                backgroundColor: const Color(0xFF2A314A),
                child: Icon(_iconFor(item.mediaType), color: PatoghTheme.orange),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(item.author, style: const TextStyle(fontWeight: FontWeight.w900)),
                    Text(
                      '${item.mediaType.label} • ${item.createdAtLabel}',
                      style: const TextStyle(color: Color(0xFF9BA5BC), fontSize: 10),
                    ),
                  ],
                ),
              ),
              if (item.verifiedAttendance)
                const Tooltip(
                  message: 'حضور تأییدشده',
                  child: Icon(Icons.verified_rounded, color: Color(0xFFAEDCC0), size: 20),
                ),
            ],
          ),
          if (!isText) ...[
            const SizedBox(height: 12),
            ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: Container(
                height: 150,
                width: double.infinity,
                color: const Color(0xFF222222),
                child: item.mediaType == MemoryMediaType.photo && item.mediaUrl != null
                    ? Image.network(
                        item.mediaUrl!,
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => Center(
                          child: Icon(_iconFor(item.mediaType), size: 46, color: Colors.white38),
                        ),
                      )
                    : Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(_iconFor(item.mediaType), size: 42, color: Colors.white54),
                            const SizedBox(height: 5),
                            Text(
                              item.mediaType == MemoryMediaType.video
                                  ? 'ویدئو ثبت شده'
                                  : 'فایل صوتی ثبت شده',
                              style: const TextStyle(color: Colors.white54, fontSize: 10),
                            ),
                          ],
                        ),
                      ),
              ),
            ),
          ],
          if ((item.mediaType == MemoryMediaType.video || item.mediaType == MemoryMediaType.audio) &&
              item.mediaUrl != null && item.mediaUrl!.isNotEmpty) ...[
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: () => launchUrl(
                  Uri.parse(item.mediaUrl!),
                  mode: LaunchMode.externalApplication,
                ),
                icon: Icon(item.mediaType == MemoryMediaType.video
                    ? Icons.play_circle_fill_rounded
                    : Icons.volume_up_rounded),
                label: Text(item.mediaType == MemoryMediaType.video ? 'پخش ویدئو' : 'پخش فایل صوتی'),
              ),
            ),
          ],
          if (item.caption.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(item.caption, style: const TextStyle(height: 1.7)),
          ],
          const SizedBox(height: 12),
          Wrap(
            spacing: 7,
            runSpacing: 7,
            children: [
              Chip(label: Text(item.visibility.label)),
              Chip(
                label: Text(
                  item.retentionDays == 0
                      ? 'یادگاری دائمی'
                      : 'نمایش مشترک ${item.retentionDays} روز',
                ),
              ),
              if (item.sharedToTimeline)
                Chip(
                  label: Text(
                    item.moderationStatus == 'pending'
                        ? 'در انتظار بررسی تایم‌لاین'
                        : 'اشتراک در تایم‌لاین',
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  IconData _iconFor(MemoryMediaType type) {
    switch (type) {
      case MemoryMediaType.photo:
        return Icons.photo_rounded;
      case MemoryMediaType.video:
        return Icons.videocam_rounded;
      case MemoryMediaType.text:
        return Icons.edit_note_rounded;
      case MemoryMediaType.audio:
        return Icons.mic_rounded;
      case MemoryMediaType.guestbook:
        return Icons.menu_book_rounded;
    }
  }

  Future<void> _addMemory(BuildContext context) async {
    final captionController = TextEditingController();
    var mediaType = MemoryMediaType.text;
    var visibility = MemoryVisibility.eventMembers;
    var retentionDays = 365;
    String? circleId;
    SelectedMedia? selectedMedia;
    var uploading = false;

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setLocalState) {
          final requiresMedia = mediaType == MemoryMediaType.photo ||
              mediaType == MemoryMediaType.video ||
              mediaType == MemoryMediaType.audio;
          return AlertDialog(
            title: const Text('ثبت یادگاری'),
            content: SizedBox(
              width: 440,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    DropdownButtonFormField<MemoryMediaType>(
                      initialValue: mediaType,
                      decoration: const InputDecoration(labelText: 'نوع محتوا'),
                      items: MemoryMediaType.values
                          .map((item) => DropdownMenuItem(value: item, child: Text(item.label)))
                          .toList(),
                      onChanged: uploading
                          ? null
                          : (value) {
                              if (value != null) {
                                setLocalState(() {
                                  mediaType = value;
                                  selectedMedia = null;
                                });
                              }
                            },
                    ),
                    if (requiresMedia) ...[
                      const SizedBox(height: 10),
                      OutlinedButton.icon(
                        onPressed: uploading
                            ? null
                            : () async {
                                SelectedMedia? picked;
                                if (mediaType == MemoryMediaType.photo) {
                                  final files = await MediaService.pickImages();
                                  picked = files.isEmpty ? null : files.first;
                                } else if (mediaType == MemoryMediaType.video) {
                                  picked = await MediaService.pickVideo();
                                } else {
                                  final files = await MediaService.pickAudio();
                                  picked = files.isEmpty ? null : files.first;
                                }
                                if (picked != null) {
                                  setLocalState(() => selectedMedia = picked);
                                }
                              },
                        icon: const Icon(Icons.attach_file_rounded),
                        label: Text(selectedMedia?.fileName ?? 'انتخاب فایل'),
                      ),
                    ],
                    const SizedBox(height: 10),
                    TextField(
                      controller: captionController,
                      maxLines: 4,
                      decoration: InputDecoration(
                        labelText: 'خاطره / توضیح',
                        hintText: 'چیزی که می‌خواهی از این برنامه به یادگار بماند...',
                      ),
                    ),
                    const SizedBox(height: 10),
                    DropdownButtonFormField<MemoryVisibility>(
                      initialValue: visibility,
                      decoration: const InputDecoration(labelText: 'چه کسانی ببینند؟'),
                      items: const [
                        MemoryVisibility.privateOnly,
                        MemoryVisibility.eventMembers,
                        MemoryVisibility.circle,
                      ].map((item) => DropdownMenuItem(value: item, child: Text(item.label))).toList(),
                      onChanged: uploading
                          ? null
                          : (value) {
                              if (value != null) {
                                setLocalState(() {
                                  visibility = value;
                                  if (value != MemoryVisibility.circle) {
                                    circleId = null;
                                  }
                                });
                              }
                            },
                    ),
                    if (visibility == MemoryVisibility.circle) ...[
                      const SizedBox(height: 10),
                      DropdownButtonFormField<String>(
                        initialValue: circleId,
                        decoration: const InputDecoration(labelText: 'انتخاب حلقه'),
                        items: v9State.circles.map((circle) {
                          final id = circle['id']?.toString() ?? '';
                          final title = circle['title']?.toString() ?? 'حلقه';
                          return DropdownMenuItem(value: id, child: Text(title));
                        }).toList(),
                        onChanged: uploading
                            ? null
                            : (value) => setLocalState(() => circleId = value),
                      ),
                    ],
                    const SizedBox(height: 10),
                    DropdownButtonFormField<int>(
                      initialValue: retentionDays,
                      decoration: const InputDecoration(labelText: 'ماندگاری در فضای مشترک'),
                      items: const [
                        DropdownMenuItem(value: 30, child: Text('۳۰ روز')),
                        DropdownMenuItem(value: 365, child: Text('یک سال')),
                        DropdownMenuItem(value: 0, child: Text('دائمی')),
                      ],
                      onChanged: uploading
                          ? null
                          : (value) {
                              if (value != null) setLocalState(() => retentionDays = value);
                            },
                    ),
                    const SizedBox(height: 8),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: uploading ? null : () => Navigator.pop(dialogContext),
                child: const Text('انصراف'),
              ),
              FilledButton(
                onPressed: uploading
                    ? null
                    : () async {
                        final caption = captionController.text.trim();
                        if (requiresMedia && selectedMedia == null) {
                          ScaffoldMessenger.of(dialogContext).showSnackBar(
                            const SnackBar(content: Text('ابتدا فایل را انتخاب کن.')),
                          );
                          return;
                        }
                        if (!requiresMedia && caption.isEmpty) return;
                        if (visibility == MemoryVisibility.circle &&
                            (circleId == null || circleId!.isEmpty)) {
                          ScaffoldMessenger.of(dialogContext).showSnackBar(
                            const SnackBar(content: Text('یک حلقه انتخاب کن.')),
                          );
                          return;
                        }
                        setLocalState(() => uploading = true);
                        try {
                          String? mediaAssetId;
                          if (AppConfig.useSupabase && selectedMedia != null) {
                            final attachment = await MediaService.uploadValidated(
                              selectedMedia!,
                              scope: 'memory',
                            );
                            mediaAssetId = attachment.id;
                          }
                          await v9State.addMemory(
                            eventId: widget.eventId,
                            eventTitle: widget.eventTitle,
                            author: appState.profile?.name ?? 'کاربر پاتوق',
                            caption: caption,
                            mediaType: mediaType,
                            visibility: visibility,
                            retentionDays: retentionDays,
                            sharedToTimeline: false,
                            mediaAssetId: mediaAssetId,
                            circleId: circleId,
                          );
                          if (dialogContext.mounted) Navigator.pop(dialogContext);
                        } catch (error) {
                          if (dialogContext.mounted) {
                            ScaffoldMessenger.of(dialogContext).showSnackBar(
                              SnackBar(content: Text('ثبت خاطره انجام نشد: $error')),
                            );
                          }
                        } finally {
                          if (dialogContext.mounted) setLocalState(() => uploading = false);
                        }
                      },
                child: uploading
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Text('ثبت خاطره'),
              ),
            ],
          );
        },
      ),
    );
    captionController.dispose();
  }
}
