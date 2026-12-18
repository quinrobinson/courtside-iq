// Local-first switch - local-first LF7, made per-phone in LF17 (PR 1)
//
// Two layers:
//
// - [kLocalFirstBuild]: is this a local-first build at all. Off in every store
//   build until local-first ships. Turn it on for a debug run with
//     flutter run --dart-define=LOCAL_FIRST=true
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

const bool kLocalFirstBuild = bool.fromEnvironment('LOCAL_FIRST');

bool _phoneIsHome = false;

/// Whether this phone reads and writes the on-device database right now.
bool get kLocalFirst => kLocalFirstBuild && _phoneIsHome;

/// Set only by `phone_move.dart`, which owns the decision.
void setPhoneIsHome(bool value) => _phoneIsHome = value;
