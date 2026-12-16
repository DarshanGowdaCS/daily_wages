import 'models.dart';

/// Translations for the main labels. Missing languages fall back to English.
const Map<String, Map<AppLanguage, String>> _strings = {
  'next': {AppLanguage.english: 'NEXT', AppLanguage.hindi: 'आगे'},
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
  'what_work': {
    AppLanguage.english: 'What work do you do?',
    AppLanguage.hindi: 'आप कौन सा काम करते हैं?',
  },
  'tap_skills': {
    AppLanguage.english: 'Tap all that you can do (or press 🎤 and speak)',
    AppLanguage.hindi: 'जो काम आप कर सकते हैं उन्हें छुएं',
  },
  'namaste': {AppLanguage.english: 'Namaste', AppLanguage.hindi: 'नमस्ते'},
  'available_today': {
    AppLanguage.english: 'I am available today',
    AppLanguage.hindi: 'मैं आज उपलब्ध हूँ',
  },
  'owners_see': {
    AppLanguage.english: 'Business owners can see you',
    AppLanguage.hindi: 'मालिक आपको देख सकते हैं',
  },
  'find_work': {
    AppLanguage.english: 'FIND WORK NEAR ME',
    AppLanguage.hindi: 'पास में काम खोजें',
  },
  'my_jobs': {AppLanguage.english: 'My Jobs', AppLanguage.hindi: 'मेरे काम'},
  'my_money': {AppLanguage.english: 'My Money', AppLanguage.hindi: 'मेरी कमाई'},
  'my_rating': {
    AppLanguage.english: 'My Rating',
    AppLanguage.hindi: 'मेरी रेटिंग',
  },
  'help': {AppLanguage.english: 'Help', AppLanguage.hindi: 'मदद'},
  'home': {AppLanguage.english: 'Home', AppLanguage.hindi: 'होम'},
  'jobs': {AppLanguage.english: 'Jobs', AppLanguage.hindi: 'काम'},
  'me': {AppLanguage.english: 'Me', AppLanguage.hindi: 'मैं'},
  'workers': {AppLanguage.english: 'Workers', AppLanguage.hindi: 'मज़दूर'},
  'profile': {AppLanguage.english: 'Profile', AppLanguage.hindi: 'प्रोफ़ाइल'},
  'apply': {AppLanguage.english: 'APPLY', AppLanguage.hindi: 'आवेदन करें'},
  'jobs_near': {
    AppLanguage.english: 'Jobs Near You',
    AppLanguage.hindi: 'आपके पास काम',
  },
  'post_job': {
    AppLanguage.english: 'POST NEW JOB',
    AppLanguage.hindi: 'नया काम डालें',
  },
  'find_workers': {
    AppLanguage.english: 'FIND WORKERS NEAR ME',
    AppLanguage.hindi: 'पास में मज़दूर खोजें',
  },
  'language': {AppLanguage.english: 'Language', AppLanguage.hindi: 'भाषा'},
  'alerts': {AppLanguage.english: 'Alerts', AppLanguage.hindi: 'अलर्ट'},
  'logout': {AppLanguage.english: 'LOG OUT', AppLanguage.hindi: 'लॉग आउट'},
};

String translate(AppLanguage language, String key) {
  final entry = _strings[key];
  if (entry == null) return key;
  return entry[language] ?? entry[AppLanguage.english] ?? key;
}
