# Manual Desktop switching

This is an opt-in local test for Desktop 26.1215.40051 on macOS with a single browser login in the default file store. Live acceptance is pending. Other versions, custom homes, API keys, multiple saved sessions and keyring storage are outside the test.

## Try it

1. Choose **Profiles → Use saved profiles… → Use profiles**. Include the account currently signed in to Desktop. Disabled, ambiguous and mismatched profiles are skipped. Use **Connect** only to replace an expired login.
2. Finish active work. Quit Desktop with **⌘Q** and close CLI and IDE sessions that use its sign-in.
3. Choose **Switch…** in the menu or **Profiles**. Check the destination address, then choose **Switch & Open**. Check the account and workspace in Desktop before sending a message.
4. Repeat in reverse. To remove a link, first switch away from that profile, then click **Remove Desktop access**. This removes its recovery copy from Keychain and keeps its monitoring login.

The checkmark identifies the selected local login. It cannot prove which user will serve a request. A different account may see local project context, memory or skills. Individual chats may remain tied to their original user. Ligents does not copy or reassign chats.

## What changes

Linking stores profile identities only. Each switch checks the saved login again. While Desktop uses a profile, Ligents checks its limits against the selected local login without forcing a refresh. It pauses scheduled pings for that profile. Switching away returns any rotated login to the profile only if its original sign-in has not changed independently.

At confirmation, Ligents checks for running clients, saves the latest outgoing login to Keychain and replaces the local sign-in under the shared file lock. It opens Desktop and checks the local identity again. Other programs that ignore the lock can still interfere. Ligents never force-quits Desktop or sends a test message.

## Recovery

If opening fails, Ligents can restore the previous sign-in only while Desktop is closed and the file still matches the replacement. If the result is uncertain, check the account in Desktop. Quit it, then use **Profiles → Review interrupted switch… → Keep current sign-in**. This clears the pending operation without replaying it or replacing a file. If the account does not match either profile, sign in normally to one of them first.

## Test coverage

The tests use temporary profiles, an in-memory vault and a simulated launcher. They cover switching without a browser, login rotation, mismatches, rollback and interrupted operations. Real Keychain access, launch, routing and chat continuity still need a manual check.
