import 'package:flutter/material.dart';
import 'package:patogh/config/app_config.dart';
import 'package:patogh/models/patogh_event.dart';
import 'package:patogh/models/v8_models.dart';
import 'package:patogh/pages/category_events_page.dart';
import 'package:patogh/pages/event_detail_page.dart';
import 'package:patogh/pages/iran_location_picker_page.dart';
import 'package:patogh/pages/event_request_page.dart';
import 'package:patogh/pages/reservation_reminder_page.dart';
import 'package:patogh/state/app_state.dart';
import 'package:patogh/theme/patogh_theme.dart';
import 'package:patogh/widgets/category_card.dart';
import 'package:patogh/widgets/event_card.dart';

class ReservationPage extends StatefulWidget {
  const ReservationPage({super.key});

  @override
  State<ReservationPage> createState() => _ReservationPageState();
}

class _ReservationPageState extends State<ReservationPage> {
  int selectedTab = 0;
  String query = '';
  String scopeFilter = 'همه';

  final tabs = const ['دسته‌بندی', 'جدیدترین', 'تخفیف‌ها', 'رزرو من'];

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: AnimatedBuilder(
        animation: appState,
        builder: (context, _) {
          return CustomScrollView(
            slivers: [
              SliverToBoxAdapter(child: _header()),
              SliverToBoxAdapter(child: _search()),
              SliverToBoxAdapter(child: _location()),
              SliverToBoxAdapter(child: _scopeFilters()),
              SliverToBoxAdapter(child: _campaignBanner()),
              SliverToBoxAdapter(child: _hero()),
              SliverToBoxAdapter(child: _eventRequestShortcut()),
              SliverToBoxAdapter(child: _tabs()),
              if (selectedTab == 0) _categories() else _eventList(),
            ],
          );
        },
      ),
    );
  }

  Widget _header() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 18, 22, 8),
      child: Row(
        children: [
          const Icon(Icons.dark_mode_outlined, size: 30),
          const Spacer(),
          Column(
            children: [
              const Text(
                'رزرو پاتوق',
                style: TextStyle(fontSize: 23, fontWeight: FontWeight.w900),
              ),
              if (appState.profile != null)
                Text(
                  'سلام ${appState.profile!.name}',
                  style: const TextStyle(
                    color: Color(0xFF9F9F9F),
                    fontSize: 10,
                  ),
                ),
            ],
          ),
          const Spacer(),
          const SizedBox(width: 30),
        ],
      ),
    );
  }

  Widget _search() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 12, 22, 8),
      child: TextField(
        onChanged: (value) => setState(() => query = value),
        decoration: const InputDecoration(
          hintText: 'جست‌وجو',
          prefixIcon: Icon(Icons.search_rounded, size: 34),
          contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 15),
        ),
      ),
    );
  }

  Widget _location() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 4, 22, 14),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: _pickLocation,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: Row(
            children: [
              const Icon(Icons.location_on_outlined, color: PatoghTheme.blue),
              const SizedBox(width: 6),
              Text(
                'شهر ${appState.selectedCity}',
                style: const TextStyle(color: PatoghTheme.blue, fontSize: 13),
              ),
              const SizedBox(width: 4),
              const Icon(Icons.expand_more_rounded, color: PatoghTheme.blue, size: 18),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _pickLocation() async {
    final choice = await Navigator.of(context).push<LocationChoice>(
      MaterialPageRoute(
        builder: (_) => IranLocationPickerPage(
          initialProvince: appState.selectedProvince,
          initialCity: appState.selectedCity,
        ),
      ),
    );
    if (choice != null) {
      await appState.setSelectedLocation(choice.province, choice.city);
    }
  }

  bool _matchesSelectedCity(PatoghEvent event) {
    final city = appState.selectedCity.trim();
    if (city.isEmpty || city == 'همه') return true;
    final area = event.area.replaceAll('ي', 'ی').replaceAll('ك', 'ک').trim();
    final normalizedCity = city.replaceAll('ي', 'ی').replaceAll('ك', 'ک').trim();
    return area.contains(normalizedCity);
  }

  Widget _scopeFilters() {
    const scopes = ['همه', 'محلی', 'شهری', 'منطقه‌ای', 'کشوری'];
    return SizedBox(
      height: 44,
      child: ListView.separated(
        padding: const EdgeInsets.symmetric(horizontal: 22),
        scrollDirection: Axis.horizontal,
        itemCount: scopes.length,
        separatorBuilder: (_, _) => const SizedBox(width: 7),
        itemBuilder: (context, index) {
          final scope = scopes[index];
          return ChoiceChip(
            label: Text(scope),
            selected: scopeFilter == scope,
            onSelected: (_) => setState(() => scopeFilter = scope),
          );
        },
      ),
    );
  }

  Widget _campaignBanner() {
    final items = appState.banners
        .where((item) => item.placement == 'home')
        .toList();
    if (items.isEmpty) return const SizedBox.shrink();
    final banner = items.first;
    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 0, 22, 14),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(22),
        child: AspectRatio(
          aspectRatio: 16 / 9,
          child: banner.imageAsset != null
              ? Image.asset(
                  banner.imageAsset!,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) =>
                      _campaignFallback(banner.title, banner.subtitle),
                )
              : banner.imageUrl != null
              ? Image.network(
                  banner.imageUrl!,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) =>
                      _campaignFallback(banner.title, banner.subtitle),
                )
              : _campaignFallback(banner.title, banner.subtitle),
        ),
      ),
    );
  }

  Widget _campaignFallback(String title, String subtitle) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: const BoxDecoration(gradient: PatoghTheme.brandGradient),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.end,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900),
          ),
          const SizedBox(height: 4),
          Text(subtitle),
        ],
      ),
    );
  }

  Widget _eventRequestShortcut() {
    if (AppConfig.useSupabase && !AppConfig.batch1ServicesEnabled) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 0, 22, 16),
      child: OutlinedButton.icon(
        onPressed: () {
          Navigator.of(
            context,
          ).push(MaterialPageRoute(builder: (_) => const EventRequestPage()));
        },
        icon: const Icon(Icons.add_task_rounded),
        label: const Text('رویداد مدنظرت نیست؟ درخواست بده'),
      ),
    );
  }

  Widget _hero() {
    final cityEvents = appState.events.where(_matchesSelectedCity).toList();
    if (cityEvents.isEmpty) return const SizedBox.shrink();
    final featured = cityEvents.length > 1 ? cityEvents[1] : cityEvents.first;
    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 0, 22, 18),
      child: EventCard(event: featured, onTap: () => _openEvent(featured)),
    );
  }

  Widget _tabs() {
    final icons = const [
      Icons.home_outlined,
      Icons.menu_book_rounded,
      Icons.discount_outlined,
      Icons.local_activity_outlined,
    ];

    return Container(
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: Color(0xFF3A3A3A))),
      ),
      child: Row(
        children: List.generate(tabs.length, (index) {
          final selected = selectedTab == index;
          return Expanded(
            child: InkWell(
              onTap: () => setState(() => selectedTab = index),
              child: Container(
                padding: const EdgeInsets.only(bottom: 10),
                decoration: BoxDecoration(
                  border: selected
                      ? const Border(
                          bottom: BorderSide(color: PatoghTheme.blue, width: 3),
                        )
                      : null,
                ),
                child: Column(
                  children: [
                    Icon(
                      icons[index],
                      color: selected ? Colors.white : const Color(0xFF9C9C9C),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      tabs[index],
                      style: TextStyle(
                        color: selected
                            ? Colors.white
                            : const Color(0xFF9C9C9C),
                        fontWeight: selected
                            ? FontWeight.w800
                            : FontWeight.w500,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        }),
      ),
    );
  }

  Widget _categories() {
    final activeCategories = appState.categories
        .where((category) => category.isActive)
        .toList();
    if (activeCategories.isEmpty) {
      return const SliverFillRemaining(
        hasScrollBody: false,
        child: Center(
          child: Padding(
            padding: EdgeInsets.all(28),
            child: Text(
              'در حال حاضر دسته فعالی برای نمایش وجود ندارد. کمی بعد دوباره تلاش کن.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Color(0xFFC2C9D9), height: 1.7),
            ),
          ),
        ),
      );
    }
    return SliverPadding(
      padding: const EdgeInsets.fromLTRB(22, 18, 22, 28),
      sliver: SliverGrid(
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 3,
          mainAxisSpacing: 12,
          crossAxisSpacing: 12,
          childAspectRatio: 0.82,
        ),
        delegate: SliverChildBuilderDelegate(
          (context, index) {
            final category = activeCategories[index];
            return CategoryCard(
              category: category,
              onTap: () {
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => CategoryEventsPage(category: category),
                  ),
                );
              },
            );
          },
          childCount: activeCategories.length,
        ),
      ),
    );
  }

  Widget _eventList() {
    final source = _filteredEvents();

    if (source.isEmpty) {
      return const SliverFillRemaining(
        hasScrollBody: false,
        child: Center(
          child: Text(
            'موردی پیدا نشد.',
            style: TextStyle(color: Color(0xFFC2C9D9)),
          ),
        ),
      );
    }

    return SliverPadding(
      padding: const EdgeInsets.fromLTRB(22, 18, 22, 28),
      sliver: SliverList(
        delegate: SliverChildBuilderDelegate((context, index) {
          final event = source[index];
          return Padding(
            padding: const EdgeInsets.only(bottom: 22),
            child: _reservationItem(event),
          );
        }, childCount: source.length),
      ),
    );
  }

  Widget _reservationItem(PatoghEvent event) {
    if (selectedTab == 3) {
      final reserved = appState.reservedIds.contains(event.id);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          EventCard(
            event: event,
            compact: true,
            onTap: () {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => ReservationReminderPage(event: event),
                ),
              );
            },
          ),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            decoration: BoxDecoration(
              color: reserved
                  ? const Color(0xFF153126)
                  : const Color(0xFF3A2B18),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Text(
              reserved ? 'رزرو تأیید شده' : 'در لیست انتظار',
              style: TextStyle(
                color: reserved
                    ? const Color(0xFF8DDFB9)
                    : const Color(0xFFEEDCA6),
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ],
      );
    }

    return EventCard(
      event: event,
      compact: true,
      onTap: () => _openEvent(event),
    );
  }

  List<PatoghEvent> _filteredEvents() {
    var list = appState.events.where((event) {
      if (!_matchesSelectedCity(event)) return false;
      final q = query.trim();
      if (q.isEmpty) return true;
      return event.title.contains(q) ||
          event.subtitle.contains(q) ||
          event.area.contains(q);
    }).toList();

    if (scopeFilter != 'همه') {
      list = list
          .where(
            (event) =>
                appState.policyForEvent(event.id).geographicLevel ==
                scopeFilter,
          )
          .toList();
    }

    if (selectedTab == 2) {
      list = list.where((event) => event.discounted).toList();
    }

    if (selectedTab == 3) {
      list = list
          .where(
            (event) =>
                appState.reservedIds.contains(event.id) ||
                appState.waitlistIds.contains(event.id),
          )
          .toList();
    }

    return list;
  }

  void _openEvent(PatoghEvent event) {
    Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => EventDetailPage(event: event)));
  }
}
