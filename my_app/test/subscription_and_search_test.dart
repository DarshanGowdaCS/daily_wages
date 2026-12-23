import 'package:flutter_test/flutter_test.dart';
import 'package:my_app/app_state.dart';
import 'package:my_app/contact_access.dart';
import 'package:my_app/models.dart';
import 'package:my_app/subscription_api.dart';

void main() {
  late DateTime now;
  late AppState app;
  late DemoSubscriptionApi api;
  const plans = DemoSubscriptionApi.demoPlans;

  setUp(() {
    now = DateTime(2026, 1, 1, 10);
    app = AppState(clock: () => now);
    api = app.subscriptionApi as DemoSubscriptionApi;
  });

  group('subscription', () {
    test('new business has no subscription', () async {
      await app.refreshSubscription();
      expect(app.subscription.state, SubscriptionState.notSubscribed);
      expect(app.subscription.isActive, isFalse);
      expect(api.hasAccess, isFalse);
    });

    test('a granted plan runs for the plan validity', () async {
      api.grant(plans[0]);
      await app.refreshSubscription();

      expect(app.subscription.state, SubscriptionState.active);
      expect(app.subscription.planName, 'Monthly');
      expect(app.subscription.expiresAt, now.add(const Duration(days: 30)));
    });

    test('access ends automatically at the expiry date', () async {
      api.grant(plans[0]);

      now = now.add(const Duration(days: 29, hours: 23));
      expect(api.hasAccess, isTrue);

      now = now.add(const Duration(hours: 1));
      await app.refreshSubscription();
      expect(app.subscription.state, SubscriptionState.expired);
      expect(api.hasAccess, isFalse);
    });

    test('renewing while active extends from the current expiry', () async {
      api.grant(plans[0]);
      final firstExpiry = now.add(const Duration(days: 30));
      api.grant(plans[1]);

      await app.refreshSubscription();
      expect(
        app.subscription.expiresAt,
        firstExpiry.add(const Duration(days: 90)),
      );
    });

    test('renewing after expiry starts a fresh period', () async {
      api.grant(plans[0]);
      now = now.add(const Duration(days: 40));
      await app.refreshSubscription();
      expect(app.subscription.state, SubscriptionState.expired);

      api.grant(plans[0]);
      await app.refreshSubscription();
      expect(app.subscription.state, SubscriptionState.active);
      expect(app.subscription.expiresAt, now.add(const Duration(days: 30)));
    });

    test('the subscription is cleared on sign out', () async {
      api.grant(plans[0]);
      await app.refreshSubscription();
      app.signOut();
      expect(app.subscription.state, SubscriptionState.notSubscribed);
    });

    test('exactly one demo plan is recommended', () {
      expect(plans.where((p) => p.recommended).map((p) => p.id), ['quarterly']);
    });
  });

  group('contact access', () {
    // Nearest mason is worker 1; worker 5 has not allowed contact.
    test('unsubscribed business gets no number', () async {
      final r = await app.contactAccess.requestContact(1);
      expect(r.status, ContactAccessStatus.subscriptionRequired);
      expect(r.phoneNumber, isNull);
    });

    test(
      'subscribed business gets the number of a consenting worker',
      () async {
        api.grant(plans[0]);
        final r = await app.contactAccess.requestContact(1);
        expect(r.granted, isTrue);
        expect(formatPhone(r.phoneNumber!), '+91 90000 00001');
      },
    );

    test('worker who has not consented stays hidden when subscribed', () async {
      api.grant(plans[0]);
      final r = await app.contactAccess.requestContact(5);
      expect(r.status, ContactAccessStatus.workerNotSharing);
      expect(r.phoneNumber, isNull);
    });

    test('number is withheld again once the subscription expires', () async {
      api.grant(plans[0]);
      now = now.add(const Duration(days: 31));
      final r = await app.contactAccess.requestContact(1);
      expect(r.status, ContactAccessStatus.subscriptionRequired);
    });

    test('unknown worker is reported as not found', () async {
      api.grant(plans[0]);
      final r = await app.contactAccess.requestContact(9999);
      expect(r.status, ContactAccessStatus.notFound);
    });
  });

  group('worker profile', () {
    test('removing the main skill falls back to another selected skill', () {
      app.setSkills({Skill.mason, Skill.helper});
      app.setPrimarySkill(Skill.mason);
      app.setSkills({Skill.helper});
      expect(app.mainSkill, Skill.helper);
    });

    test('contact sharing is off until the worker agrees', () {
      expect(app.allowContactSharing, isFalse);
      app.setAllowContactSharing(true);
      expect(app.allowContactSharing, isTrue);
    });
  });
}
