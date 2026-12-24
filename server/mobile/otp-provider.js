"use strict";
// One-time-code delivery. `console` is for local development only (it prints the
// code); `aws` sends SMS through AWS End User Messaging. Anything else fails closed.

function createConsoleProvider(print = (line) => console.log(line)) {
  return {
    name: "console",
    async send(phone, code) {
      print(`[dev-otp] code for ${phone}: ${code}`);
    },
  };
}

// Requires `@aws-sdk/client-pinpoint-sms-voice-v2` and an approved origination
// identity. For India, the message body must match a DLT-registered template.
function createAwsProvider(env = process.env) {
  const region = env.AWS_REGION;
  const identity = env.SMS_ORIGINATION_IDENTITY;
  const template =
    env.OTP_MESSAGE_TEMPLATE ?? "{code} is your KaamNow verification code.";
  if (!region || !identity) {
    throw new Error(
      "AWS_REGION and SMS_ORIGINATION_IDENTITY are required for the aws OTP provider.",
    );
  }
  if (!template.includes("{code}")) {
    throw new Error("OTP_MESSAGE_TEMPLATE must contain {code}.");
  }
  let client;
  let SendTextMessageCommand;
  return {
    name: "aws",
    async send(phone, code) {
      if (!client) {
        const sdk = require("@aws-sdk/client-pinpoint-sms-voice-v2");
        SendTextMessageCommand = sdk.SendTextMessageCommand;
        client = new sdk.PinpointSMSVoiceV2Client({ region });
      }
      await client.send(
        new SendTextMessageCommand({
          DestinationPhoneNumber: phone,
          OriginationIdentity: identity,
          MessageBody: template.replace("{code}", code),
          MessageType: "TRANSACTIONAL",
          ConfigurationSetName: env.SMS_CONFIGURATION_SET || undefined,
        }),
      );
    },
  };
}

function createOtpProvider(env = process.env) {
  const kind = env.OTP_PROVIDER ?? (env.NODE_ENV === "production" ? "" : "console");
  if (kind === "console") {
    if (env.NODE_ENV === "production") {
      throw new Error("The console OTP provider cannot be used in production.");
    }
    return createConsoleProvider();
  }
  if (kind === "aws") return createAwsProvider(env);
  return null;
}

module.exports = { createOtpProvider, createConsoleProvider, createAwsProvider };
