// Local-first switch - local-first LF7, made per-phone in LF17 (PR 1)
//
// Two layers:
//
// - [kLocalFirstBuild]: is this a local-first build at all. ON BY DEFAULT
//   since 2.2.0 (LF21 prep), so a release build can't ship without it by a
//   forgotten flag. Build the old server app only on purpose, with
//     flutter run --dart-define=LOCAL_FIRST=false
//
// - [kLocalFirst]: does THIS phone read and write the on-device database right
//   now. In a local-first build it is true once the phone is home: the parent's
//   games have moved onto it (or they started fresh, or nobody is signed in).
//   A signed-in parent whose move has not finished stays on Supabase, exactly
//   as the live app works, and the move is tried again next launch. That is
//   the runbook's "on failure, stay on Supabase and retry".
//
// kLocalFirst is a getter, not a const, so every screen asks at the moment it
// reads or writes. Never cache it in a final or a const.

const bool kLocalFirstBuild = bool.fromEnvironment(
  'LOCAL_FIRST',
  defaultValue: true,
);

bool _phoneIsHome = false;

/// Whether this phone reads and writes the on-device database right now.
bool get kLocalFirst => kLocalFirstBuild && _phoneIsHome;

/// Set only by `phone_move.dart`, which owns the decision.
void setPhoneIsHome(bool value) => _phoneIsHome = value;
