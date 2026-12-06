# FileTriage release credentials

This directory is intentionally ignored by Git. Do not commit its contents or paste credentials into source files.

Place these files here before configuring the GitHub `app-store` environment:

- `distribution.p12` — Apple Distribution certificate export
- `distribution-password.txt` — password for `distribution.p12`
- `FileTriage-Mac-App-Store.provisionprofile` — profile whose application identifier is `TEAMID.com.filetriage.app`
- `AuthKey_<KEY_ID>.p8` — App Store Connect API private key
- `app-store-issuer-id.txt` — App Store Connect issuer ID
- `apple-team-id.txt` — Apple Developer Team ID

The Quire profile cannot be used because it is bound to `com.quirenote.app`. The FileTriage profile must be created in Apple Developer for `com.filetriage.app` and must have Mac App Store distribution entitlements.

After the files are present, base64-encode them into the GitHub `app-store` environment secrets used by `.github/workflows/mac-app-store.yml`. Keep the password and private key out of logs and shell history.
