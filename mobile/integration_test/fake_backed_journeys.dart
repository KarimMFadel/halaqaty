// Runs every fake-backed journey from one entry point, so the app is built
// once instead of once per file. Not named `_test.dart` on purpose: a full
// `flutter test integration_test/` run must not execute these twice.
import 'package:flutter_test/flutter_test.dart';

import 'auth_journey_test.dart' as auth_journey;
import 'chat_discovery_flow_test.dart' as chat_discovery_flow;
import 'chat_group_flow_test.dart' as chat_group_flow;
import 'chat_lifecycle_flow_test.dart' as chat_lifecycle_flow;
import 'chat_moderation_flow_test.dart' as chat_moderation_flow;
import 'chat_offline_recovery_test.dart' as chat_offline_recovery;
import 'chat_presence_flow_test.dart' as chat_presence_flow;
import 'circle_join_flow_test.dart' as circle_join_flow;
import 'circle_membership_flow_test.dart' as circle_membership_flow;
import 'circle_named_invitation_flow_test.dart' as circle_named_invitation_flow;
import 'circle_retirement_flow_test.dart' as circle_retirement_flow;
import 'circle_role_invite_flow_test.dart' as circle_role_invite_flow;
import 'circle_transfer_flow_test.dart' as circle_transfer_flow;
import 'excuse_flow_test.dart' as excuse_flow;
import 'home_flow_test.dart' as home_flow;
import 'next_assignment_flow_test.dart' as next_assignment_flow;
import 'notification_history_flow_test.dart' as notification_history_flow;
import 'profile_flow_test.dart' as profile_flow;
import 'queue_flow_test.dart' as queue_flow;
import 'quran_divisions_flow_test.dart' as quran_divisions_flow;
import 'session_summary_flow_test.dart' as session_summary_flow;

const fakeBackedJourneys = <String, void Function()>{
  'auth_journey_test.dart': auth_journey.main,
  'chat_discovery_flow_test.dart': chat_discovery_flow.main,
  'chat_group_flow_test.dart': chat_group_flow.main,
  'chat_lifecycle_flow_test.dart': chat_lifecycle_flow.main,
  'chat_moderation_flow_test.dart': chat_moderation_flow.main,
  'chat_offline_recovery_test.dart': chat_offline_recovery.main,
  'chat_presence_flow_test.dart': chat_presence_flow.main,
  'circle_join_flow_test.dart': circle_join_flow.main,
  'circle_membership_flow_test.dart': circle_membership_flow.main,
  'circle_retirement_flow_test.dart': circle_retirement_flow.main,
  'circle_named_invitation_flow_test.dart': circle_named_invitation_flow.main,
  'circle_role_invite_flow_test.dart': circle_role_invite_flow.main,
  'circle_transfer_flow_test.dart': circle_transfer_flow.main,
  'excuse_flow_test.dart': excuse_flow.main,
  'home_flow_test.dart': home_flow.main,
  'next_assignment_flow_test.dart': next_assignment_flow.main,
  'notification_history_flow_test.dart': notification_history_flow.main,
  'profile_flow_test.dart': profile_flow.main,
  'queue_flow_test.dart': queue_flow.main,
  'quran_divisions_flow_test.dart': quran_divisions_flow.main,
  'session_summary_flow_test.dart': session_summary_flow.main,
};

void main() {
  fakeBackedJourneys.forEach(group);
}
