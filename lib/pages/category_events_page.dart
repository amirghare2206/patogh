import 'package:flutter/material.dart';
import 'package:patogh/models/patogh_category.dart';
import 'package:patogh/pages/event_detail_page.dart';
import 'package:patogh/widgets/event_card.dart';
import 'package:patogh/state/app_state.dart';

class CategoryEventsPage extends StatelessWidget {
  final PatoghCategory category;

  const CategoryEventsPage({super.key, required this.category});

  bool _matchesCity(String area, String city) {
    final normalizedArea = area.replaceAll('ي', 'ی').replaceAll('ك', 'ک').trim();
    final normalizedCity = city.replaceAll('ي', 'ی').replaceAll('ك', 'ک').trim();
    return normalizedCity.isEmpty || normalizedArea.contains(normalizedCity);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(category.title),
        leading: IconButton(
          onPressed: () => Navigator.of(context).pop(),
          icon: const Icon(Icons.arrow_forward_rounded),
        ),
      ),
      body: AnimatedBuilder(
        animation: appState,
        builder: (context, _) {
          final categoryEvents = appState.events.where((event) =>
            event.categoryId == category.id && _matchesCity(event.area, appState.selectedCity)
          ).toList();
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: categoryEvents.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          'فعلاً در شهر ${appState.selectedCity} پاتوقی در این دسته ثبت نشده است.',
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: Color(0xFFC2C9D9), height: 1.6),
                        ),
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(22, 16, 22, 28),
                      itemCount: categoryEvents.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 24),
                      itemBuilder: (context, index) {
                        final event = categoryEvents[index];
                        return EventCard(
                          event: event,
                          compact: true,
                          onTap: () {
                            Navigator.of(context).push(
                              MaterialPageRoute(builder: (_) => EventDetailPage(event: event)),
                            );
                          },
                        );
                      },
                    ),
            ),
          );
        },
      ),
    );
  }
}
