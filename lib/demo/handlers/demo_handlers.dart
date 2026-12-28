// The handlers the demo server asks, in order. A slice adds its file here.
import 'package:azaman/demo/demo_server.dart';
import 'package:azaman/demo/handlers/follow_handlers.dart';
import 'package:azaman/demo/handlers/fuel_handlers.dart';
import 'package:azaman/demo/handlers/identity_handlers.dart';
import 'package:azaman/demo/handlers/launch_handlers.dart';
import 'package:azaman/demo/handlers/onboarding_handlers.dart';
import 'package:azaman/demo/handlers/loyalty_handlers.dart';
import 'package:azaman/demo/handlers/money_handlers.dart';
import 'package:azaman/demo/handlers/shop_handlers.dart';
import 'package:azaman/demo/handlers/orders_handlers.dart';
import 'package:azaman/demo/handlers/payment_request_handlers.dart';
import 'package:azaman/demo/handlers/rewards_handlers.dart';
import 'package:azaman/demo/handlers/ride_handlers.dart';
import 'package:azaman/demo/handlers/safety_handlers.dart';
import 'package:azaman/demo/handlers/shared_bill_handlers.dart';
import 'package:azaman/demo/handlers/stay_handlers.dart';
import 'package:azaman/demo/handlers/susu_handlers.dart';
import 'package:azaman/demo/handlers/table_handlers.dart';
import 'package:azaman/demo/handlers/till_phone_handlers.dart';
import 'package:azaman/demo/handlers/work_handlers.dart';

final List<DemoHandler> demoHandlers = <DemoHandler>[
  followHandler,
  launchHandler,
  safetyHandler,
  workHandler,
  onboardingHandler,
  moneyHandler,
  identityHandler,
  shopHandler,
  ordersHandler,
  stayHandler,
  rideHandler,
  tableHandler,
  sharedBillHandler,
  tillPhoneHandler,
  rewardsHandler,
  azmHandler,
  loyaltyHandler,
  fuelHandler,
  paymentRequestHandler,
  susuHandler,
];
