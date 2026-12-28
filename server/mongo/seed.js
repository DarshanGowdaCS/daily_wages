"use strict";
// Reference data the app needs to work: the skill catalogue and the default
// subscription plans. Inserted only when missing; existing rows are never
// changed, so administrator edits survive restarts.
const SKILLS = [
  ["electrician", { en: "Electrician", hi: "इलेक्ट्रीशियन", kn: "ಎಲೆಕ್ಟ್ರಿಷಿಯನ್", ta: "எலக்ட்ரீஷியன்", te: "ఎలక్ట్రీషియన్" }, "trades", 10],
  ["plumber", { en: "Plumber", hi: "प्लंबर", kn: "ಪ್ಲಂಬರ್", ta: "பிளம்பர்", te: "ప్లంబర్" }, "trades", 20],
  ["painter", { en: "Painter", hi: "पेंटर", kn: "ಪೇಂಟರ್", ta: "பெயிண்டர்", te: "పెయింటర్" }, "trades", 30],
  ["carpenter", { en: "Carpenter", hi: "बढ़ई", kn: "ಬಡಗಿ", ta: "தச்சர்", te: "వడ్రంగి" }, "trades", 40],
  ["mason", { en: "Mason", hi: "राजमिस्त्री", kn: "ಗಾರೆ ಕೆಲಸಗಾರ", ta: "கொத்தனார்", te: "తాపీ మేస్త్రీ" }, "construction", 50],
  ["constructionWorker", { en: "Construction Worker", hi: "निर्माण मज़दूर", kn: "ಕಟ್ಟಡ ಕಾರ್ಮಿಕ", ta: "கட்டுமானத் தொழிலாளி", te: "నిర్మాణ కార్మికుడు" }, "construction", 60],
  ["welder", { en: "Welder", hi: "वेल्डर", kn: "ವೆಲ್ಡರ್", ta: "வெல்டர்", te: "వెల్డర్" }, "trades", 70],
  ["driver", { en: "Driver", hi: "ड्राइवर", kn: "ಚಾಲಕ", ta: "ஓட்டுநர்", te: "డ్రైవర్" }, "transport", 80],
  ["cleaning", { en: "Cleaner", hi: "सफ़ाई कर्मी", kn: "ಸ್ವಚ್ಛತಾ ಕೆಲಸಗಾರ", ta: "துப்புரவாளர்", te: "శుభ్రపరిచేవారు" }, "services", 90],
  ["gardener", { en: "Gardener", hi: "माली", kn: "ತೋಟಗಾರ", ta: "தோட்டக்காரர்", te: "తోటమాలి" }, "services", 100],
  ["helper", { en: "Helper", hi: "मज़दूर", kn: "ಸಹಾಯಕ", ta: "உதவியாளர்", te: "సహాయకుడు" }, "services", 110],
  ["loading", { en: "Loader", hi: "लोडर", kn: "ಲೋಡರ್", ta: "சுமை தூக்குபவர்", te: "లోడర్" }, "logistics", 120],
  ["mechanic", { en: "Mechanic", hi: "मैकेनिक", kn: "ಮೆಕ್ಯಾನಿಕ್", ta: "மெக்கானிக்", te: "మెకానిక్" }, "trades", 130],
  ["farm", { en: "Agricultural Worker", hi: "खेतिहर मज़दूर", kn: "ಕೃಷಿ ಕಾರ್ಮಿಕ", ta: "விவசாயத் தொழிலாளி", te: "వ్యవసాయ కార్మికుడు" }, "agriculture", 140],
];

const PLANS = [
  ["monthly", "Monthly", 199, 30, null, ["Call any available worker"], false, 10],
  ["quarterly", "Quarterly", 499, 90, null, ["Call any available worker", "Save 16%"], true, 20],
  ["yearly", "Yearly", 1499, 365, null, ["Call any available worker", "Best value"], false, 30],
];

async function seedReferenceData(db, now = new Date()) {
  const skills = db.collection("skills");
  for (const [id, names, category, order] of SKILLS) {
    await skills.updateOne(
      { _id: id },
      {
        $setOnInsert: {
          names,
          category,
          display_order: order,
          is_active: true,
          mobile_supported: true,
          image_asset_id: null,
          image_updated_at: null,
          created_at: now,
          updated_at: now,
        },
      },
      { upsert: true },
    );
  }
  const plans = db.collection("subscription_plans");
  for (const [id, name, price, days, limit, benefits, recommended, order] of PLANS) {
    await plans.updateOne(
      { _id: id },
      {
        $setOnInsert: {
          name,
          price_inr: price,
          duration_days: days,
          contact_limit: limit,
          benefits,
          recommended,
          is_active: true,
          display_order: order,
          description: null,
          currency: "INR",
          version: 1,
          effective_from: now,
          billing_provider: "default",
          google_product_id: null,
          apple_product_id: null,
          renewal_type: "prepaid",
          created_at: now,
          updated_at: now,
        },
      },
      { upsert: true },
    );
  }
}

module.exports = { seedReferenceData };
