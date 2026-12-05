# Repository Guidelines

## Project Structure

- `src/main/` owns the Electron window, NetEase requests, and encrypted account session.
- `src/preload/` exposes the typed bridge declared in `src/shared/music.ts`. `src/renderer/` contains the React desktop interface and audio player.
- `tests/` contains automated checks for playback and lyrics. The Windows icon lives in `build/`. Compiled files and installers go to `out/` and `release/`.

## Development Commands

Use Node.js 24 on Windows x64 and run commands from the repository root. In PowerShell, use `npm.cmd` if the npm PowerShell shim is disabled.

- `npm ci` installs pinned dependencies from `package-lock.json`.
- `npm run dev` starts the Electron client with live renderer updates.
- `npm run typecheck` checks TypeScript. `npm test` runs the Node test suite.
- `npm run build` builds the app. `npm run dist` packages the Windows x64 NSIS installer.

## Style and Boundaries

Use two-space indentation, single quotes, and the surrounding TypeScript style. Name React components in PascalCase and functions and variables in camelCase. Keep network calls and account credentials in the main process. Expose individual actions through the typed preload bridge and preserve sandboxing and context isolation.

## Testing

Place regression checks in `tests/*.test.ts` and run them with `npm test`. For UI changes, use the Electron window to check both normal and narrow layouts. Verify account changes with NetEase's QR flow and a test account. The Windows installation and live service checklist is in the README.

## Commits and Pull Requests

After validating each completed feature, make a separate Git commit before starting the next feature. Use short imperative commit subjects, such as `Fix queue advance after a failed stream`. Summarize the change and what you verified in the pull request. Link relevant issues and attach screenshots for visible UI changes.
