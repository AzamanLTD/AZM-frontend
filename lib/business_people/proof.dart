// lib/business_people/proof.dart
// The acts that reach far ask for the person's face, finger or PIN: removing
// somebody, and giving a right over money or over other people. Looking,
// pausing and an ordinary job do not (product rule: PIN and biometrics belong
// to important acts).

import 'package:flutter/widgets.dart';

import 'package:azaman/services/money_unlock_flow.dart';

/// Rights that let somebody move money, set pay, or decide about people.
const _far = {
  'employees.permissions',
  'employees.terminate',
  'payroll.process',
  'payroll.disburse',
  'ewa.approve',
  'ewa.manage',
  'finance.payouts.manage',
  'finance.ledger.manage',
  'orders.refund',
};

bool reachesFar(Set<String> rights) => rights.any(_far.contains);

Future<bool> proveBeforeGiving(
  BuildContext context, {
  required String name,
  required String job,
}) => askIfItIsYou(
  context,
  title: 'Confirm it is you',
  reason: 'This lets $name decide about money or people, as $job.',
);

Future<bool> proveBeforeRemoving(BuildContext context, String name) =>
    askIfItIsYou(
      context,
      title: 'Confirm it is you',
      reason: '$name will lose access to your business.',
    );
