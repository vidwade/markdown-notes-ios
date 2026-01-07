# GitHub OAuth Integration Notes

## Summary
- Implements Issue #1 by adding a dedicated GitHub sign-in experience built on `ASWebAuthenticationSession` and a lightweight `GitHubAuthViewModel`.
- Secrets now live in a `.env` file that is copied into the bundle at build time; `EnvironmentSecrets` loads these values and validates the configuration.
- Access tokens are exchanged via the GitHub API, persisted securely in the Keychain, and used to fetch the authenticated profile for display.
- Added developer documentation (this file + `.env.example`) and UI affordances that surface configuration errors directly in-app.

## Configuring OAuth Secrets
1. Create a GitHub OAuth App with the callback `markdown-notes://oauth-callback` (or update the scheme in both `.env` and `Info.plist`).
2. Copy `.env.example` to `.env` at the repo root and fill in:
   - `GITHUB_CLIENT_ID`
   - `GITHUB_CLIENT_SECRET`
   - `GITHUB_REDIRECT_URI`
   - Optional `GITHUB_SCOPE` (defaults to `read:user`).
3. Build the app. The new "Copy .env" build phase moves the file into the application bundle so `EnvironmentSecrets` can read it at runtime.

> `.env` is gitignored. Each contributor should maintain their own local file. The app gracefully displays an in-app warning when the config is missing.

## Code Tour
- `EnvironmentSecrets.swift`: Parses `.env` (or injected environment variables) into a `GitHubOAuthConfiguration`.
- `GitHubAuthManager.swift`: Handles the OAuth handshake, token exchange, user profile fetch, and Keychain persistence.
- `GitHubAuthViewModel.swift`: Coordinates configuration validation, session restore, sign-in/out actions, and view state.
- `ContentView.swift`: Presents the GitHub login UI, error states, and the connected profile view. Includes buttons to refresh config or sign out.
- `.env.example` + `.gitignore`: Document how to supply secrets while keeping them out of source control.

## Testing & Verification
- Build/run the `markdown-notes-ios` scheme in Xcode (or via `xcodebuild -scheme markdown-notes-ios -destination 'platform=iOS Simulator,name=iPhone 15' build`).
- With a valid `.env`, tap "Sign in with GitHub" to complete the OAuth flow. You should see your GitHub avatar and username, and the token should survive relaunches.
- Without `.env`, the UI now flags the missing configuration and provides remediation steps.

## Follow-ups / Ideas
1. Persist the GitHub user profile plus token metadata in a dedicated model so sync features can observe changes.
2. Add automated UI tests that mock the OAuth callback for deterministic validation.
3. Extend scopes + API calls once sync/storage features are ready.
