#!/bin/zsh
cd /Users/tkm09082/Learning_buddy/Own_app
docker compose exec -T api node -e '
const {MongoClient}=require("mongodb");
(async()=>{const c=await MongoClient.connect(process.env.MONGODB_URI);const db=c.db("zludo");
const ph=["+919845012345","+919845067890"];
const ids=(await db.collection("mobile_users").find({phone:{$in:ph}}).project({_id:1}).toArray()).map(x=>x._id);
for(const [col,f] of [["workers","user_id"],["businesses","user_id"],["mobile_sessions","user_id"],["purchases","business_id"],["subscriptions","business_id"],["contact_events","business_id"],["mobile_users","_id"]])
 await db.collection(col).deleteMany({[f]:{$in:ids}});
console.log("cleaned",ids.length);await c.close()})()'
