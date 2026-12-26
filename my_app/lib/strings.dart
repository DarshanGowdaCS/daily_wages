import 'models.dart';
import 'strings_account.dart';
import 'strings_find.dart';
import 'strings_location.dart';
import 'strings_onboarding.dart';
import 'strings_request.dart';
import 'strings_subscription.dart';

Map<AppLanguage, String> _t(
  String en,
  String hi,
  String ta,
  String te,
  String kn,
  String mr,
  String bn,
  String gu,
) => {
  AppLanguage.english: en,
  AppLanguage.hindi: hi,
  AppLanguage.tamil: ta,
  AppLanguage.telugu: te,
  AppLanguage.kannada: kn,
  AppLanguage.marathi: mr,
  AppLanguage.bengali: bn,
  AppLanguage.gujarati: gu,
};

/// Translations for the main labels. Missing languages fall back to English.
final Map<String, Map<AppLanguage, String>> _strings = {
  'available_for_work': _t(
    'Available for Work',
    'काम के लिए उपलब्ध',
    'வேலைக்குக் கிடைக்கிறேன்',
    'పనికి అందుబాటులో ఉన్నాను',
    'ಕೆಲಸಕ್ಕೆ ಲಭ್ಯ',
    'कामासाठी उपलब्ध',
    'কাজের জন্য উপলব্ধ',
    'કામ માટે ઉપલબ્ધ',
  ),
  'available': _t(
    'Available',
    'उपलब्ध',
    'கிடைக்கிறேன்',
    'అందుబాటులో ఉన్నాను',
    'ಲಭ್ಯ',
    'उपलब्ध',
    'উপলব্ধ',
    'ઉપલબ્ધ',
  ),
  'available_hint': _t(
    'While you are Available, subscribed businesses can see your phone number.',
    'उपलब्ध रहने पर, सदस्यता वाले व्यवसाय आपका फ़ोन नंबर देख सकते हैं।',
    'நீங்கள் கிடைக்கும் போது, சந்தா பெற்ற வணிகங்கள் உங்கள் தொலைபேசி எண்ணைப் பார்க்கலாம்.',
    'మీరు అందుబాటులో ఉన్నప్పుడు, సబ్‌స్క్రిప్షన్ ఉన్న వ్యాపారాలు మీ ఫోన్ నంబర్‌ను చూడగలవు.',
    'ನೀವು ಲಭ್ಯವಿರುವಾಗ, ಚಂದಾದಾರಿಕೆ ಹೊಂದಿರುವ ವ್ಯಾಪಾರಗಳು ನಿಮ್ಮ ಫೋನ್ ಸಂಖ್ಯೆಯನ್ನು ನೋಡಬಹುದು.',
    'उपलब्ध असताना, सदस्यता असलेले व्यवसाय तुमचा फोन नंबर पाहू शकतात.',
    'উপলব্ধ থাকলে, সাবস্ক্রিপশনযুক্ত ব্যবসা আপনার ফোন নম্বর দেখতে পারবে।',
    'ઉપલબ્ધ હો ત્યારે, સબ્સ્ક્રિપ્શન ધરાવતા વ્યવસાયો તમારો ફોન નંબર જોઈ શકે છે.',
  ),
  'not_available': _t(
    'Not Available',
    'उपलब्ध नहीं',
    'கிடைக்கவில்லை',
    'అందుబాటులో లేను',
    'ಲಭ್ಯವಿಲ್ಲ',
    'उपलब्ध नाही',
    'উপলব্ধ নয়',
    'ઉપલબ્ધ નથી',
  ),
  'availability_failed': _t(
    'Could not update. Check your internet and try again.',
    'अपडेट नहीं हो सका। इंटरनेट जांचें और फिर कोशिश करें।',
    'புதுப்பிக்க முடியவில்லை. இணையத்தைச் சரிபார்த்து மீண்டும் முயற்சிக்கவும்.',
    'అప్‌డేట్ కాలేదు. ఇంటర్నెట్ చూసి మళ్లీ ప్రయత్నించండి.',
    'ಅಪ್‌ಡೇಟ್ ಆಗಲಿಲ್ಲ. ಇಂಟರ್ನೆಟ್ ಪರಿಶೀಲಿಸಿ ಮತ್ತೆ ಪ್ರಯತ್ನಿಸಿ.',
    'अपडेट झाले नाही. इंटरनेट तपासा आणि पुन्हा प्रयत्न करा.',
    'আপডেট করা যায়নি। ইন্টারনেট দেখে আবার চেষ্টা করুন।',
    'અપડેટ થઈ શક્યું નથી. ઇન્ટરનેટ તપાસો અને ફરી પ્રયાસ કરો.',
  ),
  'retry': _t(
    'Retry',
    'फिर से',
    'மீண்டும்',
    'మళ్లీ',
    'ಮತ್ತೆ',
    'पुन्हा',
    'আবার',
    'ફરી',
  ),
  'add_skills': _t(
    'Add skills',
    'हुनर जोड़ें',
    'திறன்களைச் சேர்',
    'నైపుణ్యాలు జోడించండి',
    'ಕೌಶಲ್ಯ ಸೇರಿಸಿ',
    'कौशल्ये जोडा',
    'দক্ষতা যোগ করুন',
    'કૌશલ્ય ઉમેરો',
  ),
  'no_skills_yet': _t(
    'Add your skills to find work',
    'काम पाने के लिए अपने हुनर जोड़ें',
    'வேலை கண்டுபிடிக்க உங்கள் திறன்களைச் சேர்க்கவும்',
    'పని కనుగొనడానికి మీ నైపుణ్యాలను జోడించండి',
    'ಕೆಲಸ ಹುಡುಕಲು ನಿಮ್ಮ ಕೌಶಲ್ಯ ಸೇರಿಸಿ',
    '+ दाबून तुमची कौशल्ये जोडा',
    '+ চেপে আপনার দক্ষতা যোগ করুন',
    '+ દબાવીને તમારા કૌશલ્ય ઉમેરો',
  ),
  'select_skills': _t(
    'Select Your Skills',
    'अपने हुनर चुनें',
    'உங்கள் திறன்களைத் தேர்ந்தெடுக்கவும்',
    'మీ నైపుణ్యాలను ఎంచుకోండి',
    'ನಿಮ್ಮ ಕೌಶಲ್ಯಗಳನ್ನು ಆಯ್ಕೆಮಾಡಿ',
    'तुमची कौशल्ये निवडा',
    'আপনার দক্ষতা বাছুন',
    'તમારા કૌશલ્ય પસંદ કરો',
  ),
  'save_skills': _t(
    'Save Skills',
    'हुनर सेव करें',
    'திறன்களைச் சேமி',
    'నైపుణ్యాలను సేవ్ చేయండి',
    'ಕೌಶಲ್ಯ ಉಳಿಸಿ',
    'कौशल्ये सेव्ह करा',
    'দক্ষতা সংরক্ষণ করুন',
    'કૌશલ્ય સાચવો',
  ),
  'select_one_skill': _t(
    'Select at least one skill',
    'कम से कम एक हुनर चुनें',
    'குறைந்தது ஒரு திறனைத் தேர்ந்தெடுக்கவும்',
    'కనీసం ఒక నైపుణ్యాన్ని ఎంచుకోండి',
    'ಕನಿಷ್ಠ ಒಂದು ಕೌಶಲ್ಯ ಆಯ್ಕೆಮಾಡಿ',
    'किमान एक कौशल्य निवडा',
    'অন্তত একটি দক্ষতা বাছুন',
    'ઓછામાં ઓછું એક કૌશલ્ય પસંદ કરો',
  ),
  'save_failed': _t(
    'Could not save. Try again.',
    'सेव नहीं हो सका। फिर कोशिश करें।',
    'சேமிக்க முடியவில்லை. மீண்டும் முயற்சிக்கவும்.',
    'సేవ్ కాలేదు. మళ్లీ ప్రయత్నించండి.',
    'ಉಳಿಸಲಾಗಲಿಲ್ಲ. ಮತ್ತೆ ಪ್ರಯತ್ನಿಸಿ.',
    'सेव्ह झाले नाही. पुन्हा प्रयत्न करा.',
    'সংরক্ষণ করা যায়নি। আবার চেষ্টা করুন।',
    'સાચવી શકાયું નથી. ફરી પ્રયાસ કરો.',
  ),
  'continue': {AppLanguage.english: 'CONTINUE', AppLanguage.hindi: 'जारी रखें'},
  'send_otp': {AppLanguage.english: 'SEND OTP', AppLanguage.hindi: 'OTP भेजें'},
  'your_mobile': {
    AppLanguage.english: 'Your Mobile Number',
    AppLanguage.hindi: 'आपका मोबाइल नंबर',
  },
  'enter_code': {
    AppLanguage.english: 'Enter 4-digit code',
    AppLanguage.hindi: '4 अंकों का कोड डालें',
  },
  'help': {AppLanguage.english: 'Help', AppLanguage.hindi: 'मदद'},
  'home': {AppLanguage.english: 'Home', AppLanguage.hindi: 'होम'},
  'profile': {AppLanguage.english: 'Profile', AppLanguage.hindi: 'प्रोफ़ाइल'},
  'find_workers': {
    AppLanguage.english: 'Find Workers',
    AppLanguage.hindi: 'मज़दूर खोजें',
  },
  'subscription': {
    AppLanguage.english: 'Subscription',
    AppLanguage.hindi: 'सदस्यता',
  },
  'my_skills': {
    AppLanguage.english: 'My Skills',
    AppLanguage.hindi: 'मेरे हुनर',
  },
  'language': {AppLanguage.english: 'Language', AppLanguage.hindi: 'भाषा'},
  'logout': {AppLanguage.english: 'LOG OUT', AppLanguage.hindi: 'लॉग आउट'},
};

String translate(AppLanguage language, String key) {
  final entry =
      _strings[key] ??
      accountStrings[key] ??
      findStrings[key] ??
      requestStrings[key] ??
      subscriptionStrings[key] ??
      locationStrings[key] ??
      onboardingStrings[key];
  if (entry == null) return key;
  return entry[language] ?? entry[AppLanguage.english] ?? key;
}
