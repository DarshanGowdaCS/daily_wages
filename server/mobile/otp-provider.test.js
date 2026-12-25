"use strict";
const { test } = require("node:test");
const assert = require("node:assert/strict");
const { createOtpProvider, buildOtpMessage } = require("./otp-provider");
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

test("the app hash makes the SMS readable by Android autofill", () => {
  const t = "{code} is your KaamNow verification code.";
  assert.equal(buildOtpMessage(t, "472581", ""), "472581 is your KaamNow verification code.");
  assert.equal(
    buildOtpMessage(t, "472581", "FA+9qCX9VSu"),
    "<#> 472581 is your KaamNow verification code.\nFA+9qCX9VSu",
  );
  assert.throws(() => buildOtpMessage("x".repeat(140) + "{code}", "1", "FA+9qCX9VSu"));
  const base = { OTP_PROVIDER: "aws", AWS_REGION: "ap-south-1", SMS_ORIGINATION_IDENTITY: "KAAMNW" };
  assert.throws(() => createOtpProvider({ ...base, OTP_APP_HASH: "short" }));
  assert.equal(createOtpProvider({ ...base, OTP_APP_HASH: "FA+9qCX9VSu" }).name, "aws");
});

test("phone numbers are normalised to +91 and invalid ones are refused", () => {
  assert.equal(normalizePhone("98765 43210"), "+919876543210");
  assert.equal(normalizePhone("+91-9876543210"), "+919876543210");
  assert.equal(normalizePhone("919876543210"), "+919876543210");
  assert.equal(normalizePhone("5876543210"), null);
  assert.equal(normalizePhone("98765"), null);
  assert.equal(normalizePhone(undefined), null);
});
