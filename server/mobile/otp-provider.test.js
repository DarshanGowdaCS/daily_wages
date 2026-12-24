"use strict";
const { test } = require("node:test");
const assert = require("node:assert/strict");
const { createOtpProvider } = require("./otp-provider");
const { normalizePhone } = require("./auth");

test("the console provider is development only", () => {
  assert.equal(createOtpProvider({ NODE_ENV: "development" }).name, "console");
  assert.throws(() => createOtpProvider({ NODE_ENV: "production", OTP_PROVIDER: "console" }));
});

test("without a provider in production, sign-in stays disabled", () => {
  assert.equal(createOtpProvider({ NODE_ENV: "production" }), null);
});

test("the aws provider needs its region, sender and a template with a code", () => {
  assert.throws(() => createOtpProvider({ OTP_PROVIDER: "aws" }));
  assert.throws(() =>
    createOtpProvider({
      OTP_PROVIDER: "aws",
      AWS_REGION: "ap-south-1",
      SMS_ORIGINATION_IDENTITY: "KAAMNW",
      OTP_MESSAGE_TEMPLATE: "no placeholder",
    }),
  );
  assert.equal(
    createOtpProvider({ OTP_PROVIDER: "aws", AWS_REGION: "ap-south-1", SMS_ORIGINATION_IDENTITY: "KAAMNW" }).name,
    "aws",
  );
});

test("phone numbers are normalised to +91 and invalid ones are refused", () => {
  assert.equal(normalizePhone("98765 43210"), "+919876543210");
  assert.equal(normalizePhone("+91-9876543210"), "+919876543210");
  assert.equal(normalizePhone("919876543210"), "+919876543210");
  assert.equal(normalizePhone("5876543210"), null);
  assert.equal(normalizePhone("98765"), null);
  assert.equal(normalizePhone(undefined), null);
});
