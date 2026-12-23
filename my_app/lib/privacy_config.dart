/// Contact details shown in Help & Support and the privacy notice. They are
/// null until the business publishes real ones; nothing is made up here.
class SupportContacts {
  const SupportContacts({this.email, this.phone, this.grievanceEmail});

  final String? email;
  final String? phone;
  final String? grievanceEmail;
}

const SupportContacts kSupportContacts = SupportContacts();
