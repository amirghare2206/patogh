from pathlib import Path
import re
import yaml

root = Path(__file__).resolve().parents[1]
checks = []

def check(label, condition):
    checks.append((label, bool(condition)))

theme = (root / "lib/theme/patogh_theme.dart").read_text()
shell = (root / "lib/pages/root_shell.dart").read_text()
home = (root / "lib/pages/home_page.dart").read_text()
pub = yaml.safe_load((root / "pubspec.yaml").read_text())

participant = shell.split("case UserRole.participant:", 1)[1]
participant = participant.split("\n    }\n  }\n}", 1)[0] if "\n    }\n  }\n}" in participant else participant

expected_colors = [
    "0xFF101226", "0xFF191D39", "0xFF24294C", "0xFF2D325A",
    "0xFF39416F", "0xFFFF6B35", "0xFF19C4BA", "0xFF39A7FF",
    "0xFF7C4DFF", "0xFFFF4081", "0xFFFFC43D", "0xFF5ED6A7",
]
check("V28 brand palette matches the approved high-contrast reference", all(c in theme for c in expected_colors))
check("Header filled-tonal controls use the teal brand container", "secondaryContainer: teal" in theme and "onSecondaryContainer:" in theme)
check("Text buttons use the orange brand action color", "foregroundColor: orange" in theme)
check("Search/input corners use the reference 22-unit radius", "borderRadius: BorderRadius.circular(22)" in theme)
check("Story ring uses the multicolor brand gradient", "colors: [orange, pink, purple, teal]" in theme)
check("Participant bottom navigation contains four destinations", "pages: [HomePage(), SocialHubPage(), ServicesHubPage(), GamePage()]" in participant)
check("Participant bottom navigation does not contain a profile destination", "_NavItem(Icons.person_rounded" not in participant and "ProfilePage()" not in participant)
check("Participant active navigation color is orange", "appState.role == UserRole.participant" in shell and "? PatoghTheme.orange" in shell)
check("Navigation no longer paints an active capsule background", "accent.withAlpha(24)" not in shell and "AnimatedContainer(" not in shell)
check("Profile remains available from the home header", "tooltip: 'پروفایل من'" in home and "const ProfilePage()" in home)
check("Own story ring uses the same brand gradient", "gradient: PatoghTheme.brandGradient" in home)
check("Story list and carousel remain on home page", all(x in home for x in ["_stories(context)", "_bannerCarousel(context, banners)", "_serviceCategories(context)"]))
check("Three-column pastel category cards remain intact", "crossAxisCount: 3" in home and "_pastelPalette" in home)
check("Home header logo and tagline remain intact", all(x in home for x in ["assets/branding/patogh_logo.png", "'پاتوق'", "آدم‌ها، تجربه‌ها و جمع‌های واقعی"]))
check("Approved screenshot references are packaged", all((root / "docs/design_reference" / f"V28_ANDROID_HOME_REFERENCE_0{i}.webp").exists() for i in [1, 2]))
check("V28 reference design remains packaged in V30 build", pub.get("version") == "1.0.0+31" and (root / "docs/design_reference/V28_ANDROID_HOME_REFERENCE_01.webp").exists() and (root / "docs/design_reference/V28_ANDROID_HOME_REFERENCE_02.webp").exists())
check("No V28 database migration was introduced", not list((root / "backend/supabase/migrations").glob("*v28*")))

print("=== PATOGH V28 REFERENCE DESIGN PREFLIGHT ===")
for label, ok in checks:
    print(("PASS" if ok else "FAIL") + " | " + label)
print(f"RESULT: {sum(ok for _, ok in checks)}/{len(checks)}")
raise SystemExit(0 if all(ok for _, ok in checks) else 1)
