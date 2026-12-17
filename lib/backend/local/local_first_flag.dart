// Local-first switch - local-first LF7
//
// false: the app reads and writes Supabase, exactly as the live app does.
// true:  the app reads and writes the on-device database instead.
//
// MUST stay false in any build sent to the stores until the existing-user
// migration (runbook LF17) ships. Flipping it without that migration would show
// every existing parent an empty app.
//
// Developers can turn it on for a debug run without editing this file:
//   flutter run --dart-define=LOCAL_FIRST=true
const bool kLocalFirst = bool.fromEnvironment('LOCAL_FIRST');
