# Security policy

## Reporting a vulnerability

Please do not open a public issue. Email **mobo@cybrosys.com** with a
description, the steps to reproduce it and the app version.

## Supported versions

Security fixes are made for the latest released version.

## Good to know

- Passwords are kept in the platform's secure storage (Android Keystore, iOS
  Keychain).
- Server certificates are verified: a server must present one the device trusts.
- `http://` servers are allowed for local networks. The password is then sent
  unencrypted, so prefer `https://`.
