// Removes named DEMO accounts (and their dependent records) from the isolated
// zludo_demo database so a capture scenario can sign them up from scratch.
// Run: docker exec -i own_app-mongo-1 sh -c 'mongosh --quiet -u zludo_root -p "$MONGO_INITDB_ROOT_PASSWORD" --authenticationDatabase admin zludo_demo' < reset_accounts.js
const phones = ["+916000000101", "+916000000102", "+916000000103", "+916000000301", "+916000000302"];
const users = db.mobile_users.find({ phone: { $in: phones } }).toArray();
const ids = users.map((u) => u._id);
const subs = db.subscriptions.find({ business_id: { $in: ids } }).toArray().map((s) => s._id);
print("users", users.length);
db.contact_events.deleteMany({ subscription_id: { $in: subs } });
db.subscriptions.deleteMany({ business_id: { $in: ids } });
db.purchases.deleteMany({ business_id: { $in: ids } });
db.media_assets.deleteMany({ owner_id: { $in: ids } });
db.mobile_sessions.deleteMany({ user_id: { $in: ids } });
db.workers.deleteMany({ user_id: { $in: ids } });
db.businesses.deleteMany({ _id: { $in: ids } });
db.mobile_users.deleteMany({ _id: { $in: ids } });
db.mobile_otp_challenges.deleteMany({ phone: { $in: phones } });
print("done", db.mobile_users.countDocuments(), "users remain");
