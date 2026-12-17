// The app's on-device insights, on the shared on-device database -
// local-first LF13. Only reached with the local-first switch on.

import '/backend/ondevice_ai/app_insight_engine.dart';
import '/courtside_iq/local_store/local_insights.dart';
import 'local_database.dart';

final LocalInsights appLocalInsights = LocalInsights(
  () => LocalDatabase.instance,
  appInsightEngine,
);
