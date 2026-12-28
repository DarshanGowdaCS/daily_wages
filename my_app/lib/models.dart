import 'package:material_ui/material_ui.dart';

enum AppLanguage {
  hindi('हिन्दी', 'Hindi'),
  english('English', ''),
  tamil('தமிழ்', 'Tamil'),
  telugu('తెలుగు', 'Telugu'),
  kannada('ಕನ್ನಡ', 'Kannada'),
  marathi('मराठी', 'Marathi'),
  bengali('বাংলা', 'Bengali'),
  gujarati('ગુજરાતી', 'Gujarati');

  const AppLanguage(this.native, this.latin);
  final String native;
  final String latin;
}

enum UserRole { worker, business }

/// Enum names are persisted, so never rename a value.
enum Skill {
  electrician(
    '⚡',
    Icons.electrical_services,
    'Electrician',
    'इलेक्ट्रीशियन',
    'எலக்ட்ரீஷியன்',
    'ఎలక్ట్రీషియన్',
    'ಎಲೆಕ್ಟ್ರಿಷಿಯನ್',
    'इलेक्ट्रिशियन',
    'ইলেকট্রিশিয়ান',
    'ઇલેક્ટ્રિશિયન',
  ),
  plumber(
    '🚰',
    Icons.plumbing,
    'Plumber',
    'प्लंबर',
    'பிளம்பர்',
    'ప్లంబర్',
    'ಪ್ಲಂಬರ್',
    'प्लंबर',
    'প্লাম্বার',
    'પ્લમ્બર',
  ),
  painter(
    '🎨',
    Icons.format_paint,
    'Painter',
    'पेंटर',
    'பெயிண்டர்',
    'పెయింటర్',
    'ಪೇಂಟರ್',
    'पेंटर',
    'পেইন্টার',
    'પેઇન્ટર',
  ),
  carpenter(
    '🔨',
    Icons.carpenter,
    'Carpenter',
    'बढ़ई',
    'தச்சர்',
    'వడ్రంగి',
    'ಬಡಗಿ',
    'सुतार',
    'কাঠমিস্ত্রি',
    'સુથાર',
  ),
  mason(
    '🧱',
    Icons.foundation,
    'Mason',
    'राजमिस्त्री',
    'கொத்தனார்',
    'తాపీ మేస్త్రీ',
    'ಗಾರೆ ಕೆಲಸಗಾರ',
    'गवंडी',
    'রাজমিস্ত্রি',
    'કડિયો',
  ),
  constructionWorker(
    '👷',
    Icons.engineering,
    'Construction Worker',
    'निर्माण मज़दूर',
    'கட்டுமானத் தொழிலாளி',
    'నిర్మాణ కార్మికుడు',
    'ಕಟ್ಟಡ ಕಾರ್ಮಿಕ',
    'बांधकाम कामगार',
    'নির্মাণ শ্রমিক',
    'બાંધકામ કામદાર',
  ),
  welder(
    '🔥',
    Icons.local_fire_department,
    'Welder',
    'वेल्डर',
    'வெல்டர்',
    'వెల్డర్',
    'ವೆಲ್ಡರ್',
    'वेल्डर',
    'ওয়েল্ডার',
    'વેલ્ડર',
  ),
  driver(
    '🚗',
    Icons.directions_car,
    'Driver',
    'ड्राइवर',
    'ஓட்டுநர்',
    'డ్రైవర్',
    'ಚಾಲಕ',
    'चालक',
    'চালক',
    'ડ્રાઇવર',
  ),
  cleaning(
    '🧹',
    Icons.cleaning_services,
    'Cleaner',
    'सफ़ाई कर्मी',
    'துப்புரவாளர்',
    'శుభ్రపరిచేవారు',
    'ಸ್ವಚ್ಛತಾ ಕೆಲಸಗಾರ',
    'सफाई कामगार',
    'পরিচ্ছন্নতাকর্মী',
    'સફાઈ કામદાર',
  ),
  gardener(
    '🌳',
    Icons.yard,
    'Gardener',
    'माली',
    'தோட்டக்காரர்',
    'తోటమాలి',
    'ತೋಟಗಾರ',
    'माळी',
    'মালি',
    'માળી',
  ),
  helper(
    '🏗️',
    Icons.handyman,
    'Helper',
    'मज़दूर',
    'உதவியாளர்',
    'సహాయకుడు',
    'ಸಹಾಯಕ',
    'मदतनीस',
    'সহকারী',
    'મદદનીશ',
  ),
  loading(
    '🚚',
    Icons.local_shipping,
    'Loader',
    'लोडर',
    'சுமை தூக்குபவர்',
    'లోడర్',
    'ಲೋಡರ್',
    'हमाल',
    'লোডার',
    'લોડર',
  ),
  mechanic(
    '🔧',
    Icons.build,
    'Mechanic',
    'मैकेनिक',
    'மெக்கானிக்',
    'మెకానిక్',
    'ಮೆಕ್ಯಾನಿಕ್',
    'मेकॅनिक',
    'মেকানিক',
    'મિકેનિક',
  ),
  farm(
    '🌾',
    Icons.agriculture,
    'Agricultural Worker',
    'खेतिहर मज़दूर',
    'விவசாயத் தொழிலாளி',
    'వ్యవసాయ కార్మికుడు',
    'ಕೃಷಿ ಕಾರ್ಮಿಕ',
    'शेतमजूर',
    'কৃষি শ্রমিক',
    'ખેત મજૂર',
  ),
  carcleaner(
    '🚿',
    Icons.local_car_wash,
    'Car Cleaner',
    'कार क्लीनर',
    'கார் கிளீனர்',
    'కార్ క్లీనర్',
    'ಕಾರ್ ಕ್ಲೀನರ್',
    'कार क्लीनर',
    'কার ক্লিনার',
    'કાર ક્લીનર',
  ),
  all(
    '🧰',
    Icons.apps,
    'alll',
    'all',
    'all',
    'all',
    'all',
    'all',
    'all',
    'all',
  );

  const Skill(
    this.emoji,
    this.icon,
    this.en,
    this.hi,
    this.ta,
    this.te,
    this.kn,
    this.mr,
    this.bn,
    this.gu,
  );

  static final Map<String, Map<AppLanguage, String>> _serverLabels = {};
  static final Map<String, String> _serverImages = {};

  static void applyServerImages(Map<String, String> urls) {
    _serverImages
      ..clear()
      ..addAll(urls);
  }

  /// Photo uploaded in the admin console; null until one exists.
  String? get imageUrl => _serverImages[name];

  static void applyServerLabels(Map<String, Map<AppLanguage, String>> labels) {
    _serverLabels
      ..clear()
      ..addAll(labels);
  }

  final String emoji;
  final IconData icon;
  final String en;
  final String hi;
  final String ta;
  final String te;
  final String kn;
  final String mr;
  final String bn;
  final String gu;

  String label(AppLanguage language) =>
      _serverLabels[name]?[language] ??
      switch (language) {
        AppLanguage.english => en,
        AppLanguage.hindi => hi,
        AppLanguage.tamil => ta,
        AppLanguage.telugu => te,
        AppLanguage.kannada => kn,
        AppLanguage.marathi => mr,
        AppLanguage.bengali => bn,
        AppLanguage.gujarati => gu,
      };

  /// Bundled photo; the UI falls back to [icon] when the file is missing.
  String get asset => 'assets/skills/$name.jpg';

  /// Every work category, in display order.
  static const workerOptions = [
    electrician,
    plumber,
    painter,
    carpenter,
    mason,
    constructionWorker,
    welder,
    driver,
    cleaning,
    gardener,
    helper,
    loading,
    mechanic,
    farm,
    carcleaner,
    all,
  ];

  // Typical daily wage range in rupees, shown as a hint to workers.
  (int, int) get marketRate => switch (this) {
    mason => (750, 900),
    carpenter => (800, 1000),
    painter => (650, 850),
    helper => (500, 650),
    electrician => (800, 1100),
    plumber => (750, 1000),
    farm => (400, 600),
    loading => (500, 700),
    cleaning => (400, 550),
    constructionWorker => (600, 800),
    welder => (800, 1100),
    driver => (700, 1000),
    gardener => (450, 650),
    mechanic => (800, 1100),
    carcleaner => (400, 600),
    all => (500, 800),
  };
}

const _months = [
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

String formatDate(DateTime d) => '${d.day} ${_months[d.month - 1]} ${d.year}';

String formatRupees(int amount) {
  final s = amount.toString();
  if (s.length <= 3) return '₹$s';
  final last3 = s.substring(s.length - 3);
  var rest = s.substring(0, s.length - 3);
  final parts = <String>[];
  while (rest.length > 2) {
    parts.insert(0, rest.substring(rest.length - 2));
    rest = rest.substring(0, rest.length - 2);
  }
  if (rest.isNotEmpty) parts.insert(0, rest);
  return '₹${parts.join(',')},$last3';
}

// ---- Worker search ----

/// A worker as seen in business search results: only what the list shows.
///
/// Deliberately has no phone number or exact location: contact details only
/// come from `ContactAccessService`, which checks subscription and consent.
class AvailableWorker {
  AvailableWorker({
    required this.id,
    required this.name,
    required this.skill,
    required this.distanceKm,
    this.otherSkills = const [],
    this.avatarUrl,
    this.availableToday = true,
    this.allowContact = true,
    this.approximatePosition,
  });

  final int id;
  final String name;

  /// Coarse (about 1 km) map cell from the server; null shows no marker.
  final ({double latitude, double longitude})? approximatePosition;

  /// Primary skill.
  final Skill skill;
  final List<Skill> otherSkills;

  /// Approximate distance from the search area, never a precise one.
  final double distanceKm;
  final String? avatarUrl;

  /// True while the worker has "Available for Work" switched on.
  final bool availableToday;

  /// Worker's consent to share their number with subscribed businesses.
  final bool allowContact;

  List<Skill> get allSkills => [skill, ...otherSkills];

  /// This worker's skills that are in [wanted], main skill first.
  List<Skill> matching(Iterable<Skill> wanted) => [
    for (final s in allSkills)
      if (wanted.contains(s)) s,
  ];

  int matchCount(Iterable<Skill> wanted) => matching(wanted).length;
}
