# Contributing

Thanks for considering a contribution to BLACKBUG.

## Before opening a pull request

- Explain the user problem and the reason for the change.
- Keep changes scoped and avoid unrelated reformatting of the large installer.
- Prefer verified upstream release URLs and checksums where practical.
- Do not add API keys, personal tokens, private target data, or proprietary wordlists.
- Include the affected platform and architecture when reporting a compatibility change.

## Local checks

```bash
bash -n ./blackbug.sh
./tests/smoke-test.sh
```

These checks do not run the installer. Do not execute the complete installation on a production system as part of development or CI.

## Pull request notes

Include a summary, test results, supported platform(s), and any system changes or new external dependencies. If a change affects installation behavior, update the README and platform/troubleshooting documentation.
